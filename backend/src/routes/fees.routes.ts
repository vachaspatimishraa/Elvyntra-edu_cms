import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { getDb, withTransaction } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requirePermission } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { formatDualBranding, type OrganizationRow } from '../utils/branding.js';
import { AppError, NotFoundError } from '../utils/errors.js';
import { buildPaginatedResponse, parsePagination } from '../utils/pagination.js';
import { assertOrgScoped, nextSequenceNo, programDisplaySql, roundMoney } from '../utils/validation.js';

export const feesRouter = Router();
feesRouter.use(requireAuth, requireTenant);

const FEE_READ_PERMS = ['fees.view', 'fees.structures.manage', 'fees.invoices.manage', 'fees.payments.collect'];

function getLocalToday(now = new Date()): string {
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
}

// Summary KPIs
feesRouter.get(
  '/summary',
  requirePermission(...FEE_READ_PERMS),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const today = getLocalToday();
    const totals = (await db.queryOne<Record<string, number>>(
      `SELECT
         COALESCE(SUM(CASE WHEN status != 'waived' THEN total_amount - discount_amount + fine_amount ELSE 0 END), 0)::double precision AS total_billed,
         COALESCE(SUM(paid_amount), 0)::double precision AS total_collected,
         COALESCE(SUM(CASE WHEN status != 'waived' THEN GREATEST(0, total_amount - discount_amount + fine_amount - paid_amount) ELSE 0 END), 0)::double precision AS total_pending,
         COALESCE(SUM(CASE WHEN status = 'waived' THEN total_amount ELSE 0 END), 0)::double precision AS waived_amount,
         COUNT(CASE WHEN status IN ('unpaid', 'partial', 'overdue') AND due_date < $1 AND (total_amount - discount_amount + fine_amount - paid_amount) > 0 THEN 1 END)::int AS overdue_count,
         COALESCE(SUM(CASE WHEN status IN ('unpaid', 'partial', 'overdue') AND due_date < $2 AND (total_amount - discount_amount + fine_amount - paid_amount) > 0
           THEN (total_amount - discount_amount + fine_amount - paid_amount) ELSE 0 END), 0)::double precision AS overdue_amount
       FROM fee_invoices
       WHERE organization_id = $3`,
      [today, today, req.tenantId],
    ))!;

    const paymentCount =
      (await db.queryOne<{ cnt: number }>('SELECT COUNT(*)::int AS cnt FROM fee_payments WHERE organization_id = $1', [
        req.tenantId,
      ]))?.cnt ?? 0;

    res.json({
      totalBilled: roundMoney(totals.total_billed || 0),
      totalCollected: roundMoney(totals.total_collected || 0),
      totalPending: roundMoney(totals.total_pending || 0),
      waivedAmount: roundMoney(totals.waived_amount || 0),
      overdueCount: totals.overdue_count || 0,
      overdueAmount: roundMoney(totals.overdue_amount || 0),
      totalPaymentsCount: paymentCount,
    });
  }),
);

// Fee Heads
feesRouter.get(
  '/heads',
  requirePermission(...FEE_READ_PERMS),
  asyncHandler(async (req, res) => {
    const items = await getDb().query('SELECT * FROM fee_heads WHERE organization_id = $1 ORDER BY name ASC', [
      req.tenantId,
    ]);
    res.json({ items });
  }),
);

feesRouter.post(
  '/heads',
  requirePermission('fees.structures.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      name: z.string().min(2),
      code: z.string().min(2),
      description: z.string().optional(),
    });
    const data = schema.parse(req.body);
    const id = uuidv4();
    const db = getDb();
    await db.run('INSERT INTO fee_heads (id, organization_id, name, code, description) VALUES ($1, $2, $3, $4, $5)', [
      id,
      req.tenantId,
      data.name.trim(),
      data.code.trim().toUpperCase(),
      data.description || null,
    ]);
    res.status(201).json({ item: await db.queryOne('SELECT * FROM fee_heads WHERE id = $1', [id]) });
  }),
);

// Fee Structures
feesRouter.get(
  '/structures',
  requirePermission(...FEE_READ_PERMS),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const structures = await db.query<Record<string, unknown>>(
      `SELECT fs.*, ${programDisplaySql('p')} AS program_name, c.name AS cohort_name, ses.name AS session_name
       FROM fee_structures fs
       JOIN academic_programs p ON p.id = fs.program_id
       LEFT JOIN academic_cohorts c ON c.id = fs.cohort_id
       JOIN academic_sessions ses ON ses.id = fs.session_id
       WHERE fs.organization_id = $1
       ORDER BY fs.created_at DESC`,
      [req.tenantId],
    );

    const itemSql = `
      SELECT fsi.*, fh.name AS head_name, fh.code AS head_code
      FROM fee_structure_items fsi
      JOIN fee_heads fh ON fh.id = fsi.fee_head_id
      WHERE fsi.structure_id = $1
    `;
    for (const s of structures) {
      s.items = await db.query(itemSql, [s.id]);
    }
    res.json({ items: structures });
  }),
);

feesRouter.post(
  '/structures',
  requirePermission('fees.structures.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      sessionId: z.string().min(1),
      programId: z.string().min(1),
      cohortId: z.string().optional(),
      name: z.string().min(2),
      frequency: z.enum(['one_time', 'monthly', 'quarterly', 'semester', 'annual']),
      items: z
        .array(
          z.object({
            feeHeadId: z.string().min(1),
            amount: z.number().nonnegative(),
          }),
        )
        .min(1),
    });
    const data = schema.parse(req.body);
    const total = roundMoney(data.items.reduce((acc, i) => acc + i.amount, 0));
    const id = uuidv4();

    await withTransaction(async (db) => {
      await assertOrgScoped(db, 'academic_sessions', data.sessionId, req.tenantId!, 'Academic session');
      await assertOrgScoped(db, 'academic_programs', data.programId, req.tenantId!, 'Program');
      await assertOrgScoped(db, 'academic_cohorts', data.cohortId, req.tenantId!, 'Cohort');
      for (const item of data.items) {
        await assertOrgScoped(db, 'fee_heads', item.feeHeadId, req.tenantId!, 'Fee head');
      }

      await db.run(
        `INSERT INTO fee_structures (id, organization_id, session_id, program_id, cohort_id, name, frequency, total_amount)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
        [id, req.tenantId, data.sessionId, data.programId, data.cohortId || null, data.name.trim(), data.frequency, total],
      );

      const insItemSql = 'INSERT INTO fee_structure_items (id, structure_id, fee_head_id, amount) VALUES ($1, $2, $3, $4)';
      for (const item of data.items) {
        await db.run(insItemSql, [uuidv4(), id, item.feeHeadId, roundMoney(item.amount)]);
      }
    });

    res.status(201).json({ item: await getDb().queryOne('SELECT * FROM fee_structures WHERE id = $1', [id]) });
  }),
);

feesRouter.delete(
  '/structures/:id',
  requirePermission('fees.structures.manage'),
  asyncHandler(async (req, res) => {
    const info = await getDb().run('DELETE FROM fee_structures WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (info.rowCount === 0) throw new NotFoundError('Fee structure not found');
    res.json({ deleted: true });
  }),
);

// Invoices
feesRouter.get(
  '/invoices',
  requirePermission(...FEE_READ_PERMS),
  asyncHandler(async (req, res) => {
    const status = typeof req.query.status === 'string' ? req.query.status : null;
    const studentId = typeof req.query.studentId === 'string' ? req.query.studentId : null;
    const paging = parsePagination(req.query as Record<string, unknown>, 100, 500);
    const params: unknown[] = [req.tenantId];
    let whereSql = 'WHERE fi.organization_id = ?';
    if (status) {
      whereSql += ' AND fi.status = ?';
      params.push(status);
    }
    if (studentId) {
      whereSql += ' AND fi.student_id = ?';
      params.push(studentId);
    }

    const db = getDb();
    const total = (await db.queryOne<{ cnt: number }>(`SELECT COUNT(*)::int AS cnt FROM fee_invoices fi ${whereSql}`, params))?.cnt ?? 0;
    const sql = `
      WITH paged AS (
        SELECT fi.*
        FROM fee_invoices fi
        ${whereSql}
        ORDER BY fi.created_at DESC
        LIMIT ? OFFSET ?
      )
      SELECT p0.*,
             s.first_name || ' ' || s.last_name AS student_name,
             s.admission_no,
             s.program_id,
             s.cohort_id,
             ${programDisplaySql('p')} AS program_name,
             c.name AS cohort_name,
             ROUND((p0.total_amount - p0.discount_amount + p0.fine_amount - p0.paid_amount)::numeric, 2)::double precision AS balance_amount
      FROM paged p0
      JOIN students s ON s.id = p0.student_id
      LEFT JOIN academic_programs p ON p.id = s.program_id
      LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
      ORDER BY p0.created_at DESC
    `;
    const items = await db.query(sql, [...params, paging.limit, paging.offset]);
    res.json(buildPaginatedResponse(items, total, paging));
  }),
);

feesRouter.post(
  '/invoices',
  requirePermission('fees.invoices.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      studentId: z.string().min(1),
      structureId: z.string().optional(),
      sessionId: z.string().optional(),
      title: z.string().min(2).max(200),
      dueDate: z.string().min(8).max(20),
      totalAmount: z.number().min(0.01),
      discountAmount: z.number().nonnegative().optional(),
      discountReason: z.string().max(400).optional(),
    });
    const data = schema.parse(req.body);
    const totalAmt = roundMoney(data.totalAmount);
    const discAmt = roundMoney(data.discountAmount ?? 0);
    if (discAmt > totalAmt) {
      throw new AppError('Discount amount cannot exceed total invoice amount', 400, 'INVALID_DISCOUNT');
    }
    const initialStatus = totalAmt - discAmt <= 0.001 ? 'paid' : 'unpaid';

    const id = uuidv4();

    await withTransaction(async (db) => {
      const stu = await db.queryOne<{ id: string; session_id: string | null }>(
        'SELECT id, session_id FROM students WHERE id = $1 AND organization_id = $2',
        [data.studentId, req.tenantId],
      );
      if (!stu) throw new NotFoundError('Student not found');

      await assertOrgScoped(db, 'fee_structures', data.structureId, req.tenantId!, 'Fee structure');
      await assertOrgScoped(db, 'academic_sessions', data.sessionId, req.tenantId!, 'Academic session');

      const invoiceNo = await nextSequenceNo(db, 'fee_invoices', 'invoice_no', req.tenantId!, 'INV');
      await db.run(
        `INSERT INTO fee_invoices (
           id, organization_id, student_id, session_id, structure_id, invoice_no,
           title, due_date, total_amount, discount_amount, discount_reason, fine_amount, paid_amount, status, created_by
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, 0, 0, $12, $13)`,
        [
          id,
          req.tenantId,
          data.studentId,
          data.sessionId || stu.session_id || null,
          data.structureId || null,
          invoiceNo,
          data.title.trim(),
          data.dueDate,
          totalAmt,
          discAmt,
          data.discountReason || null,
          initialStatus,
          req.user!.id,
        ],
      );

      if (data.structureId) {
        const structItems = await db.query<{ fee_head_id: string; label: string; amount: number }>(
          `SELECT fsi.fee_head_id, fh.name AS label, fsi.amount
           FROM fee_structure_items fsi
           JOIN fee_heads fh ON fh.id = fsi.fee_head_id
           WHERE fsi.structure_id = $1`,
          [data.structureId],
        );
        const insItemSql = 'INSERT INTO fee_invoice_items (id, invoice_id, fee_head_id, label, amount) VALUES ($1, $2, $3, $4, $5)';
        for (const si of structItems) {
          await db.run(insItemSql, [uuidv4(), id, si.fee_head_id, si.label, si.amount]);
        }
      }
    });

    res.status(201).json({ item: await getDb().queryOne('SELECT * FROM fee_invoices WHERE id = $1', [id]) });
  }),
);

feesRouter.get(
  '/invoices/:id',
  requirePermission(...FEE_READ_PERMS),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const item = await db.queryOne(
      `SELECT fi.*,
              s.first_name || ' ' || s.last_name AS student_name,
              s.admission_no, s.phone AS student_phone,
              s.program_id, s.cohort_id,
              ${programDisplaySql('p')} AS program_name, c.name AS cohort_name,
              ROUND((fi.total_amount - fi.discount_amount + fi.fine_amount - fi.paid_amount)::numeric, 2)::double precision AS balance_amount
       FROM fee_invoices fi
       JOIN students s ON s.id = fi.student_id
       LEFT JOIN academic_programs p ON p.id = s.program_id
       LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
       WHERE fi.id = $1 AND fi.organization_id = $2`,
      [req.params.id, req.tenantId],
    );
    if (!item) throw new NotFoundError('Fee invoice not found');

    const items = await db.query('SELECT * FROM fee_invoice_items WHERE invoice_id = $1', [req.params.id]);
    const payments = await db.query(
      `SELECT fp.*, u.full_name AS collected_by_name
       FROM fee_payments fp
       LEFT JOIN users u ON u.id = fp.collected_by
       WHERE fp.invoice_id = $1 AND fp.organization_id = $2
       ORDER BY fp.paid_at DESC`,
      [req.params.id, req.tenantId],
    );

    res.json({ item, items, payments });
  }),
);

feesRouter.patch(
  '/invoices/:id',
  requirePermission('fees.invoices.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      discountAmount: z.number().nonnegative().optional(),
      discountReason: z.string().optional(),
      fineAmount: z.number().nonnegative().optional(),
      dueDate: z.string().min(8).optional(),
      waive: z.boolean().optional(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const inv = await db.queryOne<{
      id: string;
      total_amount: number;
      discount_amount: number;
      fine_amount: number;
      paid_amount: number;
      due_date: string;
      status: string;
    }>('SELECT * FROM fee_invoices WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    if (!inv) throw new NotFoundError('Fee invoice not found');

    const newDiscount = data.discountAmount !== undefined ? roundMoney(data.discountAmount) : inv.discount_amount;
    if (newDiscount > inv.total_amount + 0.001) {
      throw new AppError('Discount amount cannot exceed total invoice amount', 400, 'INVALID_DISCOUNT');
    }
    const newFine = data.fineAmount !== undefined ? roundMoney(data.fineAmount) : inv.fine_amount;
    const payable = roundMoney(inv.total_amount - newDiscount + newFine);
    if (payable < inv.paid_amount - 0.001) {
      throw new AppError('Net payable amount cannot be less than already paid amount', 400, 'INVALID_ADJUSTMENT');
    }

    let nextStatus = inv.status;
    if (data.waive) {
      if (inv.paid_amount > 0) {
        throw new AppError('Cannot waive an invoice that already has payments', 400, 'HAS_PAYMENTS');
      }
      nextStatus = 'waived';
    } else if (inv.status !== 'waived') {
      nextStatus = inv.paid_amount >= payable - 0.001 ? 'paid' : inv.paid_amount > 0 ? 'partial' : 'unpaid';
    }

    await db.run(
      `UPDATE fee_invoices SET
         discount_amount = $1,
         discount_reason = COALESCE($2, discount_reason),
         fine_amount = $3,
         due_date = COALESCE($4, due_date),
         status = $5
       WHERE id = $6 AND organization_id = $7`,
      [newDiscount, data.discountReason ?? null, newFine, data.dueDate ?? null, nextStatus, req.params.id, req.tenantId],
    );

    res.json({ item: await db.queryOne('SELECT * FROM fee_invoices WHERE id = $1', [req.params.id]) });
  }),
);

feesRouter.delete(
  '/invoices/:id',
  requirePermission('fees.invoices.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const inv = await db.queryOne<{ id: string; paid_amount: number }>(
      'SELECT id, paid_amount FROM fee_invoices WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!inv) throw new NotFoundError('Fee invoice not found');
    if (inv.paid_amount > 0) {
      throw new AppError('Cannot delete an invoice with recorded payments', 400, 'HAS_PAYMENTS');
    }
    await db.run('DELETE FROM fee_invoices WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    res.json({ deleted: true });
  }),
);

feesRouter.post(
  '/invoices/bulk-generate',
  requirePermission('fees.invoices.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      structureId: z.string().min(1),
      cohortId: z.string().min(1),
      dueDate: z.string().min(8),
      title: z.string().optional(),
    });
    const data = schema.parse(req.body);

    const createdCount = await withTransaction(async (db) => {
      const structure = await db.queryOne<{ id: string; name: string; total_amount: number; session_id: string }>(
        'SELECT * FROM fee_structures WHERE id = $1 AND organization_id = $2',
        [data.structureId, req.tenantId],
      );
      if (!structure) throw new NotFoundError('Fee structure not found');

      await assertOrgScoped(db, 'academic_cohorts', data.cohortId, req.tenantId!, 'Cohort');

      const structItems = await db.query<{ fee_head_id: string; label: string; amount: number }>(
        `SELECT fsi.fee_head_id, fh.name AS label, fsi.amount
         FROM fee_structure_items fsi
         JOIN fee_heads fh ON fh.id = fsi.fee_head_id
         WHERE fsi.structure_id = $1`,
        [structure.id],
      );

      const students = await db.query<{ id: string }>(
        "SELECT id FROM students WHERE organization_id = $1 AND cohort_id = $2 AND status = 'active'",
        [req.tenantId, data.cohortId],
      );

      if (students.length === 0) {
        throw new AppError('No active students found in the selected section/semester', 400, 'NO_ACTIVE_STUDENTS');
      }

      const existingStudentIds = new Set(
        (
          await db.query<{ student_id: string }>(
            `SELECT DISTINCT student_id FROM fee_invoices
             WHERE organization_id = $1 AND structure_id = $2 AND status != 'waived'`,
            [req.tenantId, data.structureId],
          )
        ).map((r) => r.student_id),
      );
      const pendingStudents = students.filter((s) => !existingStudentIds.has(s.id));
      if (pendingStudents.length === 0) {
        throw new AppError(
          'Invoices for this fee structure have already been generated for all active students in this section/semester',
          409,
          'DUPLICATE_BULK_INVOICE',
        );
      }

      const initialStatus = structure.total_amount <= 0 ? 'paid' : 'unpaid';
      let count = 0;
      const insItemSql = 'INSERT INTO fee_invoice_items (id, invoice_id, fee_head_id, label, amount) VALUES ($1, $2, $3, $4, $5)';
      for (const stu of pendingStudents) {
        const invId = uuidv4();
        const invoiceNo = await nextSequenceNo(db, 'fee_invoices', 'invoice_no', req.tenantId!, 'INV');
        await db.run(
          `INSERT INTO fee_invoices (
             id, organization_id, student_id, session_id, structure_id, invoice_no,
             title, due_date, total_amount, discount_amount, fine_amount, paid_amount, status, created_by
           ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, 0, 0, 0, $10, $11)`,
          [invId, req.tenantId, stu.id, structure.session_id, structure.id, invoiceNo, data.title || structure.name, data.dueDate, structure.total_amount, initialStatus, req.user!.id],
        );

        for (const si of structItems) {
          await db.run(insItemSql, [uuidv4(), invId, si.fee_head_id, si.label, si.amount]);
        }
        count += 1;
      }
      return count;
    });

    res.status(201).json({ generatedInvoices: createdCount });
  }),
);

// Payments & Receipts
feesRouter.get(
  '/payments',
  requirePermission(...FEE_READ_PERMS),
  asyncHandler(async (req, res) => {
    const paging = parsePagination(req.query as Record<string, unknown>, 100, 500);
    const db = getDb();
    const total =
      (await db.queryOne<{ cnt: number }>('SELECT COUNT(*)::int AS cnt FROM fee_payments WHERE organization_id = $1', [
        req.tenantId,
      ]))?.cnt ?? 0;
    const items = await db.query(
      `WITH paged AS (
         SELECT fp.*
         FROM fee_payments fp
         WHERE fp.organization_id = $1
         ORDER BY fp.paid_at DESC
         LIMIT $2 OFFSET $3
       )
       SELECT p0.*, fi.invoice_no, fi.title AS invoice_title,
              s.first_name || ' ' || s.last_name AS student_name, s.admission_no,
              s.program_id, s.cohort_id,
              ${programDisplaySql('p')} AS program_name, c.name AS cohort_name,
              u.full_name AS collected_by_name
       FROM paged p0
       JOIN fee_invoices fi ON fi.id = p0.invoice_id
       JOIN students s ON s.id = p0.student_id
       LEFT JOIN academic_programs p ON p.id = s.program_id
       LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
       LEFT JOIN users u ON u.id = p0.collected_by
       ORDER BY p0.paid_at DESC`,
      [req.tenantId, paging.limit, paging.offset],
    );
    res.json(buildPaginatedResponse(items, total, paging));
  }),
);

feesRouter.post(
  '/payments',
  requirePermission('fees.payments.collect'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      invoiceId: z.string().min(1),
      amount: z.number().min(0.01),
      paymentMode: z.enum(['cash', 'upi', 'bank_transfer', 'card', 'cheque']),
      transactionRef: z.string().max(160).optional(),
      remarks: z.string().max(400).optional(),
    });
    const data = schema.parse(req.body);

    const result = await withTransaction(async (db) => {
      const inv = await db.queryOne<{
        id: string;
        student_id: string;
        total_amount: number;
        discount_amount: number;
        fine_amount: number;
        paid_amount: number;
        status: string;
      }>('SELECT * FROM fee_invoices WHERE id = $1 AND organization_id = $2', [data.invoiceId, req.tenantId]);
      if (!inv) throw new NotFoundError('Fee invoice not found');
      if (inv.status === 'waived') throw new AppError('Cannot pay a waived invoice', 400, 'INVOICE_WAIVED');

      const payable = roundMoney(inv.total_amount - inv.discount_amount + inv.fine_amount);
      const balance = roundMoney(payable - inv.paid_amount);
      const payAmt = roundMoney(data.amount);

      if (balance <= 0) {
        throw new AppError('Invoice is already fully paid', 400, 'ALREADY_PAID');
      }
      if (payAmt > balance + 0.001) {
        throw new AppError(`Payment amount (${payAmt}) exceeds remaining balance (${balance})`, 400, 'OVERPAYMENT_NOT_ALLOWED');
      }

      const paymentId = uuidv4();
      const receiptNo = await nextSequenceNo(db, 'fee_payments', 'receipt_no', req.tenantId!, 'RCPT');

      await db.run(
        `INSERT INTO fee_payments (
           id, organization_id, invoice_id, student_id, receipt_no, amount, payment_mode, transaction_ref, remarks, collected_by
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
        [paymentId, req.tenantId, inv.id, inv.student_id, receiptNo, payAmt, data.paymentMode, data.transactionRef || null, data.remarks || null, req.user!.id],
      );

      const newPaid = roundMoney(inv.paid_amount + payAmt);
      const newStatus = newPaid >= payable - 0.001 ? 'paid' : 'partial';

      await db.run('UPDATE fee_invoices SET paid_amount = $1, status = $2 WHERE id = $3', [newPaid, newStatus, inv.id]);

      return {
        payment: await db.queryOne('SELECT * FROM fee_payments WHERE id = $1', [paymentId]),
        invoice: await db.queryOne('SELECT * FROM fee_invoices WHERE id = $1', [inv.id]),
      };
    });

    res.status(201).json(result);
  }),
);

feesRouter.get(
  '/payments/:id/receipt',
  requirePermission(...FEE_READ_PERMS),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const payment = await db.queryOne(
      `SELECT fp.*, fi.invoice_no, fi.title AS invoice_title, fi.total_amount, fi.discount_amount, fi.fine_amount, fi.paid_amount,
              s.first_name || ' ' || s.last_name AS student_name, s.admission_no, s.roll_no,
              ${programDisplaySql('p')} AS program_name, c.name AS cohort_name,
              u.full_name AS collected_by_name
       FROM fee_payments fp
       JOIN fee_invoices fi ON fi.id = fp.invoice_id
       JOIN students s ON s.id = fp.student_id
       LEFT JOIN academic_programs p ON p.id = s.program_id
       LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
       LEFT JOIN users u ON u.id = fp.collected_by
       WHERE fp.id = $1 AND fp.organization_id = $2`,
      [req.params.id, req.tenantId],
    );

    if (!payment) throw new NotFoundError('Payment receipt not found');
    const org = (await db.queryOne<OrganizationRow>('SELECT * FROM organizations WHERE id = $1', [req.tenantId]))!;
    res.json({ receipt: payment, branding: formatDualBranding(org) });
  }),
);

feesRouter.get(
  '/defaulters',
  requirePermission(...FEE_READ_PERMS),
  asyncHandler(async (req, res) => {
    const paging = parsePagination(req.query as Record<string, unknown>, 100, 500);
    const db = getDb();
    const today = getLocalToday();
    const total =
      (
        await db.queryOne<{ cnt: number }>(
          `SELECT COUNT(*)::int AS cnt FROM fee_invoices fi
           WHERE fi.organization_id = $1
             AND fi.status IN ('unpaid', 'partial', 'overdue')
             AND (fi.due_date < $2 OR fi.status = 'overdue')
             AND (fi.total_amount - fi.discount_amount + fi.fine_amount - fi.paid_amount) > 0`,
          [req.tenantId, today],
        )
      )?.cnt ?? 0;
    const items = await db.query(
      `WITH paged AS (
         SELECT fi.*
         FROM fee_invoices fi
         WHERE fi.organization_id = $1
           AND fi.status IN ('unpaid', 'partial', 'overdue')
           AND (fi.due_date < $2 OR fi.status = 'overdue')
           AND (fi.total_amount - fi.discount_amount + fi.fine_amount - fi.paid_amount) > 0
         ORDER BY fi.due_date ASC
         LIMIT $3 OFFSET $4
       )
       SELECT p0.*,
              s.first_name || ' ' || s.last_name AS student_name,
              s.admission_no, s.phone AS student_phone,
              s.program_id, s.cohort_id,
              ${programDisplaySql('p')} AS program_name, c.name AS cohort_name,
              ROUND((p0.total_amount - p0.discount_amount + p0.fine_amount - p0.paid_amount)::numeric, 2)::double precision AS balance_amount
       FROM paged p0
       JOIN students s ON s.id = p0.student_id
       LEFT JOIN academic_programs p ON p.id = s.program_id
       LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
       ORDER BY p0.due_date ASC`,
      [req.tenantId, today, paging.limit, paging.offset],
    );
    res.json(buildPaginatedResponse(items, total, paging));
  }),
);
