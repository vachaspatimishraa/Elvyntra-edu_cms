import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { userHasPermission } from '../config/permissions.js';
import { getDb, withTransaction } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requirePermission } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { AppError, ConflictError, ForbiddenError, NotFoundError } from '../utils/errors.js';
import { assertOrgScoped, roundMoney } from '../utils/validation.js';

export const hrRouter = Router();
hrRouter.use(requireAuth, requireTenant);

function enumerateDates(startDate: string, endDate: string): string[] {
  const dates: string[] = [];
  const cur = new Date(`${startDate}T00:00:00Z`);
  const end = new Date(`${endDate}T00:00:00Z`);
  if (Number.isNaN(cur.getTime()) || Number.isNaN(end.getTime()) || end < cur) {
    return dates;
  }
  while (cur <= end && dates.length < 366) {
    dates.push(cur.toISOString().slice(0, 10));
    cur.setUTCDate(cur.getUTCDate() + 1);
  }
  return dates;
}

// Leave Types
hrRouter.get(
  '/leave-types',
  requirePermission('leaves.view', 'leaves.apply', 'leaves.approve'),
  asyncHandler(async (req, res) => {
    const items = await getDb().query('SELECT * FROM leave_types WHERE organization_id = $1 ORDER BY name ASC', [
      req.tenantId,
    ]);
    res.json({ items });
  }),
);

hrRouter.post(
  '/leave-types',
  requirePermission('leaves.approve'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      name: z.string().min(2),
      code: z.string().min(1),
      annualQuota: z.number().int().nonnegative(),
      isPaid: z.boolean().optional(),
    });
    const data = schema.parse(req.body);
    const id = uuidv4();
    const db = getDb();
    await db.run(
      'INSERT INTO leave_types (id, organization_id, name, code, annual_quota, is_paid) VALUES ($1, $2, $3, $4, $5, $6)',
      [id, req.tenantId, data.name.trim(), data.code.trim().toUpperCase(), data.annualQuota, data.isPaid === false ? 0 : 1],
    );
    res.status(201).json({ item: await db.queryOne('SELECT * FROM leave_types WHERE id = $1', [id]) });
  }),
);

hrRouter.delete(
  '/leave-types/:id',
  requirePermission('leaves.approve'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne('SELECT id FROM leave_types WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (!existing) throw new NotFoundError('Leave type not found');

    const hasRequest = await db.queryOne(
      'SELECT id FROM leave_requests WHERE leave_type_id = $1 AND organization_id = $2 LIMIT 1',
      [req.params.id, req.tenantId],
    );
    const hasBalance = await db.queryOne(
      'SELECT id FROM leave_balances WHERE leave_type_id = $1 AND organization_id = $2 LIMIT 1',
      [req.params.id, req.tenantId],
    );
    if (hasRequest || hasBalance) {
      throw new AppError(
        'Cannot delete leave type while leave requests or balances reference it',
        409,
        'LEAVE_TYPE_IN_USE',
      );
    }

    await db.run('DELETE FROM leave_types WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    res.json({ deleted: true });
  }),
);

// Leave Balances
hrRouter.get(
  '/leave-balances',
  requirePermission('leaves.view', 'leaves.apply', 'leaves.approve'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const year = Number(req.query.year || new Date().getFullYear());
    const canApprove = userHasPermission(req.user!, 'leaves.approve');

    const leaveTypes = await db.query<{ id: string; name: string; code: string; annual_quota: number; is_paid: number }>(
      'SELECT id, name, code, annual_quota, is_paid FROM leave_types WHERE organization_id = $1 ORDER BY name ASC',
      [req.tenantId],
    );

    const empSql = canApprove
      ? `SELECT id, employee_code, first_name || ' ' || last_name AS employee_name, department, designation
         FROM employees WHERE organization_id = $1 AND employment_status IN ('active', 'on_leave')
         ORDER BY first_name ASC`
      : `SELECT id, employee_code, first_name || ' ' || last_name AS employee_name, department, designation
         FROM employees WHERE organization_id = $1 AND user_id = $2`;

    const emps = await db.query<{
      id: string;
      employee_code: string;
      employee_name: string;
      department: string;
      designation: string;
    }>(empSql, canApprove ? [req.tenantId] : [req.tenantId, req.user!.id]);

    const balRows = await db.query<{
      employee_id: string;
      leave_type_id: string;
      used_days: number;
      allocated_days: number;
    }>(
      `SELECT employee_id, leave_type_id, COALESCE(used_days, 0) AS used_days, allocated_days
       FROM leave_balances WHERE organization_id = $1 AND year = $2`,
      [req.tenantId, year],
    );
    const balMap = new Map<string, { used_days: number; allocated_days: number }>();
    for (const r of balRows) {
      balMap.set(`${r.employee_id}:${r.leave_type_id}`, r);
    }

    const items = emps.map((emp) => {
      const balances = leaveTypes.map((lt) => {
        const row = balMap.get(`${emp.id}:${lt.id}`);
        const allocated = row?.allocated_days ?? lt.annual_quota;
        const used = row?.used_days ?? 0;
        return {
          leave_type_id: lt.id,
          leave_type_name: lt.name,
          code: lt.code,
          is_paid: lt.is_paid,
          allocated_days: allocated,
          used_days: used,
          remaining_days: Math.max(0, allocated - used),
        };
      });
      return { ...emp, year, balances };
    });

    res.json({ items, year });
  }),
);

// Leave Requests
hrRouter.get(
  '/leaves',
  requirePermission('leaves.view', 'leaves.apply', 'leaves.approve'),
  asyncHandler(async (req, res) => {
    const status = typeof req.query.status === 'string' ? req.query.status : null;
    const params: unknown[] = [req.tenantId];
    let sql = `
      SELECT lr.*, e.first_name || ' ' || e.last_name AS employee_name, e.employee_code, e.department,
             lt.name AS leave_type_name, lt.is_paid,
             u.full_name AS reviewed_by_name
      FROM leave_requests lr
      JOIN employees e ON e.id = lr.employee_id
      JOIN leave_types lt ON lt.id = lr.leave_type_id
      LEFT JOIN users u ON u.id = lr.reviewed_by
      WHERE lr.organization_id = ?
    `;
    if (!userHasPermission(req.user!, 'leaves.approve')) {
      sql += ' AND e.user_id = ?';
      params.push(req.user!.id);
    }
    if (status) {
      sql += ' AND lr.status = ?';
      params.push(status);
    }
    sql += ' ORDER BY lr.created_at DESC';
    res.json({ items: await getDb().query(sql, params) });
  }),
);

hrRouter.post(
  '/leaves',
  requirePermission('leaves.apply', 'leaves.approve'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      employeeId: z.string().optional(),
      leaveTypeId: z.string().min(1),
      startDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
      endDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
      daysCount: z.number().positive(),
      reason: z.string().min(2),
    });
    const data = schema.parse(req.body);
    if (data.endDate < data.startDate) {
      throw new AppError('endDate cannot be before startDate', 400, 'INVALID_DATE_RANGE');
    }

    const spanDays = enumerateDates(data.startDate, data.endDate).length;
    if (spanDays === 0) {
      throw new AppError('Invalid leave date range', 400, 'INVALID_DATE_RANGE');
    }
    const minDays = spanDays === 1 ? 0.5 : Math.max(1, spanDays * 0.5);
    if (data.daysCount > spanDays || data.daysCount < minDays) {
      throw new AppError(
        `daysCount (${data.daysCount}) must be between ${minDays} and ${spanDays} for the selected date range`,
        400,
        'INVALID_DAYS_COUNT',
      );
    }

    const db = getDb();
    const leaveType = await db.queryOne<{ id: string; annual_quota: number; is_paid: number }>(
      'SELECT id, annual_quota, is_paid FROM leave_types WHERE id = $1 AND organization_id = $2',
      [data.leaveTypeId, req.tenantId],
    );
    if (!leaveType) {
      throw new NotFoundError('Leave type not found in this organization');
    }

    const canApprove = userHasPermission(req.user!, 'leaves.approve');
    let empId = data.employeeId;
    if (empId) {
      const target = await db.queryOne<{ id: string; user_id: string | null }>(
        'SELECT id, user_id FROM employees WHERE id = $1 AND organization_id = $2',
        [empId, req.tenantId],
      );
      if (!target) throw new NotFoundError('Employee not found in this organization');
      if (!canApprove && target.user_id !== req.user!.id) {
        throw new ForbiddenError('You can only submit leave requests for your own employee record');
      }
    } else {
      const emp = await db.queryOne<{ id: string }>(
        'SELECT id FROM employees WHERE user_id = $1 AND organization_id = $2',
        [req.user!.id, req.tenantId],
      );
      if (!emp) throw new NotFoundError('No linked employee profile found for current user');
      empId = emp.id;
    }

    const overlapping = await db.queryOne<{ id: string; status: string; start_date: string; end_date: string }>(
      `SELECT id, status, start_date, end_date FROM leave_requests
       WHERE organization_id = $1 AND employee_id = $2
         AND status IN ('pending', 'approved')
         AND start_date <= $3 AND end_date >= $4`,
      [req.tenantId, empId, data.endDate, data.startDate],
    );
    if (overlapping) {
      throw new AppError(
        `Overlapping ${overlapping.status} leave request already exists (${overlapping.start_date} to ${overlapping.end_date})`,
        409,
        'OVERLAPPING_LEAVE',
      );
    }

    if (leaveType.is_paid === 1) {
      const leaveYear = Number.parseInt(data.startDate.slice(0, 4), 10) || new Date().getFullYear();
      const bal = await db.queryOne<{ allocated_days: number; used_days: number }>(
        `SELECT allocated_days, used_days FROM leave_balances
         WHERE organization_id = $1 AND employee_id = $2 AND leave_type_id = $3 AND year = $4`,
        [req.tenantId, empId, data.leaveTypeId, leaveYear],
      );
      const pendingRow = await db.queryOne<{ pending_days: number }>(
        `SELECT COALESCE(SUM(days_count), 0)::double precision AS pending_days
         FROM leave_requests
         WHERE organization_id = $1 AND employee_id = $2 AND leave_type_id = $3
           AND status = 'pending' AND substr(start_date, 1, 4) = $4`,
        [req.tenantId, empId, data.leaveTypeId, String(leaveYear)],
      );
      const allocated = bal?.allocated_days ?? leaveType.annual_quota;
      const used = (bal?.used_days ?? 0) + (pendingRow?.pending_days ?? 0);
      if (used + data.daysCount > allocated + 0.001) {
        throw new AppError(
          `Insufficient leave balance (remaining including pending: ${Math.max(0, roundMoney(allocated - used))} days)`,
          400,
          'INSUFFICIENT_LEAVE_BALANCE',
        );
      }
    }

    const id = uuidv4();
    await db.run(
      `INSERT INTO leave_requests (id, organization_id, employee_id, leave_type_id, start_date, end_date, days_count, reason, status)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 'pending')`,
      [id, req.tenantId, empId, data.leaveTypeId, data.startDate, data.endDate, data.daysCount, data.reason.trim()],
    );

    res.status(201).json({ item: await db.queryOne('SELECT * FROM leave_requests WHERE id = $1', [id]) });
  }),
);

hrRouter.patch(
  '/leaves/:id/decision',
  requirePermission('leaves.approve'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      decision: z.enum(['approved', 'rejected']),
      reviewNotes: z.string().optional(),
    });
    const data = schema.parse(req.body);

    const updated = await withTransaction(async (db) => {
      const lr = await db.queryOne<{
        id: string;
        employee_id: string;
        leave_type_id: string;
        start_date: string;
        end_date: string;
        days_count: number;
        status: string;
        annual_quota: number;
        is_paid: number;
      }>(
        `SELECT lr.*, lt.annual_quota, lt.is_paid
         FROM leave_requests lr
         JOIN leave_types lt ON lt.id = lr.leave_type_id
         WHERE lr.id = $1 AND lr.organization_id = $2`,
        [req.params.id, req.tenantId],
      );
      if (!lr) throw new NotFoundError('Leave request not found');
      if (lr.status !== 'pending') {
        throw new AppError(`Leave request already ${lr.status}`, 400, 'INVALID_STATE');
      }

      if (data.decision === 'approved') {
        const overlappingApproved = await db.queryOne<{ id: string; start_date: string; end_date: string }>(
          `SELECT id, start_date, end_date FROM leave_requests
           WHERE organization_id = $1 AND employee_id = $2 AND id != $3
             AND status = 'approved' AND start_date <= $4 AND end_date >= $5`,
          [req.tenantId, lr.employee_id, lr.id, lr.end_date, lr.start_date],
        );
        if (overlappingApproved) {
          throw new AppError(
            `Employee already has an approved leave overlapping ${overlappingApproved.start_date} to ${overlappingApproved.end_date}`,
            409,
            'OVERLAPPING_LEAVE',
          );
        }

        const year = Number.parseInt(lr.start_date.slice(0, 4), 10) || new Date().getFullYear();
        if (lr.is_paid === 1) {
          const bal = await db.queryOne<{ allocated_days: number; used_days: number }>(
            `SELECT allocated_days, used_days FROM leave_balances
             WHERE organization_id = $1 AND employee_id = $2 AND leave_type_id = $3 AND year = $4`,
            [req.tenantId, lr.employee_id, lr.leave_type_id, year],
          );
          const allocated = bal?.allocated_days ?? lr.annual_quota;
          const used = bal?.used_days ?? 0;
          if (used + lr.days_count > allocated + 0.001) {
            throw new AppError(
              `Insufficient leave balance to approve (remaining: ${Math.max(0, roundMoney(allocated - used))} days)`,
              400,
              'INSUFFICIENT_LEAVE_BALANCE',
            );
          }
        }
      }

      await db.run(
        `UPDATE leave_requests SET
           status = $1, reviewed_by = $2,
           reviewed_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
           review_notes = $3
         WHERE id = $4`,
        [data.decision, req.user!.id, data.reviewNotes || null, lr.id],
      );

      if (data.decision === 'approved') {
        const year = Number.parseInt(lr.start_date.slice(0, 4), 10) || new Date().getFullYear();
        await db.run(
          `INSERT INTO leave_balances (id, organization_id, employee_id, leave_type_id, year, allocated_days, used_days)
           VALUES ($1, $2, $3, $4, $5, $6, $7)
           ON CONFLICT (employee_id, leave_type_id, year)
           DO UPDATE SET used_days = leave_balances.used_days + EXCLUDED.used_days`,
          [uuidv4(), req.tenantId, lr.employee_id, lr.leave_type_id, year, lr.annual_quota, lr.days_count],
        );

        const attSql = `
          INSERT INTO employee_attendance (id, organization_id, employee_id, attendance_date, status, remarks, marked_by)
          VALUES ($1, $2, $3, $4, 'on_leave', 'Approved Leave', $5)
          ON CONFLICT (organization_id, employee_id, attendance_date)
          DO UPDATE SET status = 'on_leave', remarks = 'Approved Leave'
        `;
        for (const day of enumerateDates(lr.start_date, lr.end_date)) {
          await db.run(attSql, [uuidv4(), req.tenantId, lr.employee_id, day, req.user!.id]);
        }
      }

      return db.queryOne('SELECT * FROM leave_requests WHERE id = $1', [lr.id]);
    });

    res.json({ item: updated });
  }),
);

hrRouter.patch(
  '/leaves/:id/cancel',
  requirePermission('leaves.apply', 'leaves.approve'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const lr = await db.queryOne<{ id: string; status: string; user_id: string | null }>(
      `SELECT lr.id, lr.status, e.user_id
       FROM leave_requests lr
       JOIN employees e ON e.id = lr.employee_id
       WHERE lr.id = $1 AND lr.organization_id = $2`,
      [req.params.id, req.tenantId],
    );
    if (!lr) throw new NotFoundError('Leave request not found');
    if (!userHasPermission(req.user!, 'leaves.approve') && lr.user_id !== req.user!.id) {
      throw new ForbiddenError('You can only cancel your own pending leave requests');
    }
    if (lr.status !== 'pending') {
      throw new AppError(`Only pending leave requests can be cancelled (current: ${lr.status})`, 400, 'INVALID_STATE');
    }
    await db.run("UPDATE leave_requests SET status = 'cancelled' WHERE id = $1", [lr.id]);
    res.json({ item: await db.queryOne('SELECT * FROM leave_requests WHERE id = $1', [lr.id]) });
  }),
);

// Salary Structure
hrRouter.get(
  '/salary-structures',
  requirePermission('payroll.view', 'payroll.salary.manage', 'payroll.run'),
  asyncHandler(async (req, res) => {
    const items = await getDb().query(
      `SELECT e.id AS employee_id, e.employee_code, e.first_name || ' ' || e.last_name AS employee_name,
              e.department, e.designation, e.employee_type, e.employment_status,
              ss.id AS salary_structure_id,
              COALESCE(ss.basic_salary, 0)::double precision AS basic_salary,
              COALESCE(ss.hra, 0)::double precision AS hra,
              COALESCE(ss.allowances, 0)::double precision AS allowances,
              COALESCE(ss.pf_deduction, 0)::double precision AS pf_deduction,
              COALESCE(ss.tax_deduction, 0)::double precision AS tax_deduction,
              COALESCE(ss.other_deductions, 0)::double precision AS other_deductions,
              ss.effective_from,
              CASE WHEN ss.id IS NULL THEN 0 ELSE 1 END AS is_configured
       FROM employees e
       LEFT JOIN salary_structures ss ON ss.employee_id = e.id AND ss.organization_id = e.organization_id
       WHERE e.organization_id = $1 AND e.employment_status IN ('active', 'on_leave')
       ORDER BY e.department ASC, e.first_name ASC`,
      [req.tenantId],
    );
    res.json({ items });
  }),
);
hrRouter.put(
  '/salary-structures/:employeeId',
  requirePermission('payroll.salary.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      basicSalary: z.number().nonnegative(),
      hra: z.number().nonnegative(),
      allowances: z.number().nonnegative(),
      pfDeduction: z.number().nonnegative(),
      taxDeduction: z.number().nonnegative(),
      otherDeductions: z.number().nonnegative().optional(),
      effectiveFrom: z.string().min(8),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const emp = await db.queryOne('SELECT id FROM employees WHERE id = $1 AND organization_id = $2', [
      req.params.employeeId,
      req.tenantId,
    ]);
    if (!emp) throw new NotFoundError('Employee not found');

    await db.run(
      `INSERT INTO salary_structures (
         id, organization_id, employee_id, basic_salary, hra, allowances,
         pf_deduction, tax_deduction, other_deductions, effective_from, updated_at
       ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
       ON CONFLICT (employee_id)
       DO UPDATE SET
         basic_salary = EXCLUDED.basic_salary,
         hra = EXCLUDED.hra,
         allowances = EXCLUDED.allowances,
         pf_deduction = EXCLUDED.pf_deduction,
         tax_deduction = EXCLUDED.tax_deduction,
         other_deductions = EXCLUDED.other_deductions,
         effective_from = EXCLUDED.effective_from,
         updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')`,
      [
        uuidv4(),
        req.tenantId,
        req.params.employeeId,
        data.basicSalary,
        data.hra,
        data.allowances,
        data.pfDeduction,
        data.taxDeduction,
        data.otherDeductions ?? 0,
        data.effectiveFrom,
      ],
    );

    res.json({ item: await db.queryOne('SELECT * FROM salary_structures WHERE employee_id = $1', [req.params.employeeId]) });
  }),
);

// Payroll Runs & Payslips
hrRouter.get(
  '/payroll/runs',
  requirePermission('payroll.view', 'payroll.run'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const runs = await db.query<Record<string, unknown>>(
      'SELECT * FROM payroll_runs WHERE organization_id = $1 ORDER BY year DESC, month DESC',
      [req.tenantId],
    );

    const itemsSql = `
      SELECT pi.*, e.first_name || ' ' || e.last_name AS employee_name, e.employee_code, e.department, e.designation
      FROM payroll_items pi
      JOIN employees e ON e.id = pi.employee_id
      WHERE pi.payroll_run_id = $1
      ORDER BY e.employee_code ASC
    `;
    for (const r of runs) {
      r.items = await db.query(itemsSql, [r.id]);
    }
    res.json({ items: runs });
  }),
);

hrRouter.post(
  '/payroll/runs',
  requirePermission('payroll.run'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      month: z.number().int().min(1).max(12),
      year: z.number().int().min(2020).max(2100),
      workingDays: z.number().int().min(1).max(31).optional(),
    });
    const data = schema.parse(req.body);
    const workingDays = data.workingDays ?? 26;
    const monthPrefix = `${data.year}-${String(data.month).padStart(2, '0')}-%`;

    const createdRun = await withTransaction(async (db) => {
      const existing = await db.queryOne('SELECT id FROM payroll_runs WHERE organization_id = $1 AND month = $2 AND year = $3', [
        req.tenantId,
        data.month,
        data.year,
      ]);
      if (existing) {
        throw new ConflictError(`Payroll for ${data.month}/${data.year} has already been generated`);
      }

      const employees = await db.query<{
        id: string;
        basic_salary: number;
        hra: number;
        allowances: number;
        pf_deduction: number;
        tax_deduction: number;
        other_deductions: number;
      }>(
        `SELECT e.id, ss.basic_salary, ss.hra, ss.allowances, ss.pf_deduction, ss.tax_deduction, ss.other_deductions
         FROM employees e
         JOIN salary_structures ss ON ss.employee_id = e.id
         WHERE e.organization_id = $1 AND e.employment_status IN ('active', 'on_leave')`,
        [req.tenantId],
      );

      if (employees.length === 0) {
        throw new AppError('No active employees with configured salary structures', 400, 'NO_SALARIES');
      }

      const runId = uuidv4();
      let totalGross = 0;
      let totalDeductions = 0;
      let totalNet = 0;

      await db.run(
        `INSERT INTO payroll_runs (id, organization_id, month, year, status, generated_by)
         VALUES ($1, $2, $3, $4, 'finalized', $5)`,
        [runId, req.tenantId, data.month, data.year, req.user!.id],
      );

      const attSql = `
        SELECT attendance_date, status
        FROM employee_attendance
        WHERE organization_id = $1 AND employee_id = $2 AND attendance_date LIKE $3
      `;

      const monthStart = `${data.year}-${String(data.month).padStart(2, '0')}-01`;
      const lastDay = new Date(Date.UTC(data.year, data.month, 0)).getUTCDate();
      const monthEnd = `${data.year}-${String(data.month).padStart(2, '0')}-${String(lastDay).padStart(2, '0')}`;

      const unpaidLeaveSql = `
        SELECT lr.start_date, lr.end_date, lr.days_count
        FROM leave_requests lr
        JOIN leave_types lt ON lt.id = lr.leave_type_id
        WHERE lr.organization_id = $1 AND lr.employee_id = $2
          AND lr.status = 'approved' AND lt.is_paid = 0
          AND lr.start_date <= $3 AND lr.end_date >= $4
      `;

      const insertItemSql = `
        INSERT INTO payroll_items (
          id, organization_id, payroll_run_id, employee_id, working_days, present_days,
          paid_leave_days, lop_days, basic_salary, hra, allowances, gross_pay,
          statutory_deductions, lop_deduction, net_pay, payment_status
        ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, 'pending')
      `;

      for (const emp of employees) {
        const attRows = await db.query<{ attendance_date: string; status: string }>(attSql, [
          req.tenantId,
          emp.id,
          monthPrefix,
        ]);
        const absentDates = new Set<string>();
        let absentDays = 0;
        let halfDays = 0;
        let onLeaveDays = 0;
        let presentMarked = 0;

        for (const r of attRows) {
          if (r.status === 'absent') {
            absentDays += 1;
            absentDates.add(r.attendance_date);
          } else if (r.status === 'half_day') {
            halfDays += 1;
            presentMarked += 0.5;
          } else if (r.status === 'on_leave') {
            onLeaveDays += 1;
          } else if (r.status === 'present' || r.status === 'late') {
            presentMarked += 1;
          }
        }

        const unpaidLeaves = await db.query<{ start_date: string; end_date: string; days_count: number }>(unpaidLeaveSql, [
          req.tenantId,
          emp.id,
          monthEnd,
          monthStart,
        ]);
        let unpaidLeaveDays = 0;
        for (const ul of unpaidLeaves) {
          const overlapStart = ul.start_date > monthStart ? ul.start_date : monthStart;
          const overlapEnd = ul.end_date < monthEnd ? ul.end_date : monthEnd;
          const overlapDates = enumerateDates(overlapStart, overlapEnd);
          // Exclude dates already marked 'absent' in attendance so LOP is not double-counted.
          const nonAbsentOverlap = overlapDates.filter((d) => !absentDates.has(d)).length;
          unpaidLeaveDays +=
            ul.start_date >= monthStart && ul.end_date <= monthEnd && absentDates.size === 0
              ? ul.days_count
              : nonAbsentOverlap;
        }
        const paidLeaveDays = Math.max(0, onLeaveDays - unpaidLeaveDays);
        const lopDays = roundMoney(absentDays + halfDays * 0.5 + unpaidLeaveDays);
        const presentDays =
          presentMarked > 0 ? roundMoney(presentMarked) : Math.max(0, roundMoney(workingDays - lopDays - paidLeaveDays));

        const gross = roundMoney(emp.basic_salary + emp.hra + emp.allowances);
        const statutory = roundMoney(emp.pf_deduction + emp.tax_deduction + emp.other_deductions);
        const lopDeduction = roundMoney((gross / workingDays) * lopDays);
        const net = roundMoney(Math.max(0, gross - statutory - lopDeduction));

        totalGross = roundMoney(totalGross + gross);
        totalDeductions = roundMoney(totalDeductions + statutory + lopDeduction);
        totalNet = roundMoney(totalNet + net);

        await db.run(insertItemSql, [
          uuidv4(),
          req.tenantId,
          runId,
          emp.id,
          workingDays,
          presentDays,
          paidLeaveDays,
          lopDays,
          emp.basic_salary,
          emp.hra,
          emp.allowances,
          gross,
          statutory,
          lopDeduction,
          net,
        ]);
      }

      await db.run('UPDATE payroll_runs SET total_gross = $1, total_deductions = $2, total_net = $3 WHERE id = $4', [
        totalGross,
        totalDeductions,
        totalNet,
        runId,
      ]);

      const run = (await db.queryOne<Record<string, unknown>>('SELECT * FROM payroll_runs WHERE id = $1', [runId]))!;
      run.items = await db.query('SELECT * FROM payroll_items WHERE payroll_run_id = $1', [runId]);
      return run;
    });

    res.status(201).json({ item: createdRun });
  }),
);

hrRouter.post(
  '/payroll/runs/:id/mark-paid',
  requirePermission('payroll.run'),
  asyncHandler(async (req, res) => {
    const schema = z.object({ paymentRef: z.string().optional() });
    const data = schema.parse(req.body || {});
    await withTransaction(async (db) => {
      const run = await db.queryOne<{ id: string; status: string }>(
        'SELECT id, status FROM payroll_runs WHERE id = $1 AND organization_id = $2',
        [req.params.id, req.tenantId],
      );
      if (!run) throw new NotFoundError('Payroll run not found');
      if (run.status === 'paid') {
        throw new AppError('Payroll run has already been marked as paid', 400, 'ALREADY_PAID');
      }
      await db.run(
        `UPDATE payroll_runs
         SET status = 'paid', paid_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
         WHERE id = $1`,
        [req.params.id],
      );
      await db.run(
        `UPDATE payroll_items
         SET payment_status = 'paid', payment_ref = $1,
             paid_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
         WHERE payroll_run_id = $2`,
        [data.paymentRef || `PAY-${Date.now()}`, req.params.id],
      );
    });
    res.json({ item: await getDb().queryOne('SELECT * FROM payroll_runs WHERE id = $1', [req.params.id]) });
  }),
);

hrRouter.delete(
  '/payroll/runs/:id',
  requirePermission('payroll.run'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const run = await db.queryOne<{ id: string; status: string }>(
      'SELECT id, status FROM payroll_runs WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!run) throw new NotFoundError('Payroll run not found');
    if (run.status === 'paid') {
      throw new AppError('Cannot delete a payroll run that is already marked as paid', 400, 'ALREADY_PAID');
    }
    await db.run('DELETE FROM payroll_runs WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    res.json({ deleted: true });
  }),
);
