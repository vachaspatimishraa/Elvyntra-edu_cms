import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { isAdminRole, userHasPermission } from '../config/permissions.js';
import { getDb, withTransaction } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requirePermission, requireRoles } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { NotFoundError } from '../utils/errors.js';
import { assertProgramAccess, getUserTeachingScopes } from '../utils/teachingScope.js';
import { assertOrgScoped } from '../utils/validation.js';
import { createOrgUpiPaymentLink, type OrgPaymentConfig } from '../utils/payments.js';
import { normalizeE164Phone, sendOrgWhatsappMessage } from '../utils/whatsapp.js';

export const communicationsRouter = Router();
communicationsRouter.use(requireAuth, requireTenant);

function canSeeFeeReminders(user: Express.Request['user']): boolean {
  if (!user) return false;
  if (isAdminRole(user.role)) return true;
  return ['fees.view', 'fees.payments.collect', 'fees.reminders.send'].some((p) => userHasPermission(user, p));
}

communicationsRouter.get(
  '/notices',
  asyncHandler(async (req, res) => {
    const db = getDb();
    const userRow = await db.queryOne<{ notices_last_seen_at: string | null }>(
      'SELECT notices_last_seen_at FROM users WHERE id = $1',
      [req.user!.id],
    );
    const lastSeenAt = userRow?.notices_last_seen_at ?? null;
    const isAdmin = isAdminRole(req.user!.role);

    const items = await db.query<{
      id: string;
      created_at: string;
      audience: string;
      published_by: string | null;
      [key: string]: unknown;
    }>(
      `SELECT n.*, u.full_name AS published_by_name, c.name AS target_cohort_name, p.name AS program_name
       FROM notices n
       LEFT JOIN users u ON u.id = n.published_by
       LEFT JOIN academic_cohorts c ON c.id = n.target_cohort_id
       LEFT JOIN academic_programs p ON p.id = n.program_id
       WHERE n.organization_id = $1
         AND NOT EXISTS (
           SELECT 1 FROM user_hidden_notices uhn
           WHERE uhn.user_id = $2 AND uhn.notice_id = n.id
         )
         ${
           isAdmin
             ? ''
             : "AND (n.audience IN ('all', 'employees') OR n.published_by = $2)"
         }
       ORDER BY n.is_pinned DESC, n.created_at DESC`,
      [req.tenantId, req.user!.id],
    );
    const unreadCount = lastSeenAt
      ? items.filter((n) => String(n.created_at || '') > lastSeenAt && n.published_by !== req.user!.id).length
      : items.filter((n) => n.published_by !== req.user!.id).length;

    res.json({ items, unreadCount, lastSeenAt });
  }),
);

communicationsRouter.post(
  '/notices/mark-seen',
  asyncHandler(async (req, res) => {
    const nowIso = new Date().toISOString();
    await getDb().run('UPDATE users SET notices_last_seen_at = $1 WHERE id = $2', [nowIso, req.user!.id]);
    res.json({ unreadCount: 0, lastSeenAt: nowIso });
  }),
);

communicationsRouter.delete(
  '/notices/dismiss-all',
  asyncHandler(async (req, res) => {
    const db = getDb();
    const isAdmin = isAdminRole(req.user!.role);
    const rows = await db.query<{ id: string }>(
      `SELECT n.id FROM notices n
       WHERE n.organization_id = $1
         ${isAdmin ? '' : "AND (n.audience IN ('all', 'employees') OR n.published_by = $2)"}`,
      isAdmin ? [req.tenantId] : [req.tenantId, req.user!.id],
    );
    for (const r of rows) {
      await db.run(
        'INSERT INTO user_hidden_notices (user_id, notice_id) VALUES ($1, $2) ON CONFLICT (user_id, notice_id) DO NOTHING',
        [req.user!.id, r.id],
      );
    }
    res.json({ dismissedCount: rows.length });
  }),
);

communicationsRouter.delete(
  '/notices/:id/dismiss',
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne<{ id: string }>(
      'SELECT id FROM notices WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Notice not found');
    await db.run(
      'INSERT INTO user_hidden_notices (user_id, notice_id) VALUES ($1, $2) ON CONFLICT (user_id, notice_id) DO NOTHING',
      [req.user!.id, existing.id],
    );
    res.json({ dismissed: true });
  }),
);

communicationsRouter.post(
  '/notices',
  requirePermission('notices.manage', 'classwork.manage', 'academics.manage', 'students.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      title: z.string().min(2),
      body: z.string().min(4),
      audience: z.enum(['all', 'students', 'employees', 'program', 'cohort']).optional(),
      programId: z.string().optional().nullable(),
      targetCohortId: z.string().optional().nullable(),
      priority: z.enum(['normal', 'important', 'urgent']).optional(),
      isPinned: z.boolean().optional(),
      expiresAt: z.string().optional(),
    });
    const data = schema.parse(req.body);
    const id = uuidv4();

    await withTransaction(async (db) => {
      const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
      let effectiveAudience = data.audience || 'all';
      let effectiveProgramId = data.programId || null;
      let effectiveCohortId = data.targetCohortId || null;

      if (scopeCtx.isScoped) {
        if (!effectiveProgramId && !effectiveCohortId && scopeCtx.scopes.length > 0) {
          effectiveProgramId = scopeCtx.scopes[0].program_id;
          effectiveCohortId = scopeCtx.scopes[0].cohort_id;
        }
        if (effectiveCohortId && !effectiveProgramId) {
          const coh = await db.queryOne<{ program_id: string }>(
            'SELECT program_id FROM academic_cohorts WHERE id = $1 AND organization_id = $2',
            [effectiveCohortId, req.tenantId],
          );
          effectiveProgramId = coh?.program_id ?? null;
        }
        assertProgramAccess(scopeCtx, effectiveProgramId, 'students_view', { cohortId: effectiveCohortId });
        effectiveAudience = effectiveCohortId ? 'cohort' : 'program';
      }

      await assertOrgScoped(db, 'academic_programs', effectiveProgramId ?? undefined, req.tenantId!, 'Target program');
      await assertOrgScoped(db, 'academic_cohorts', effectiveCohortId ?? undefined, req.tenantId!, 'Target cohort');
      await db.run(
        `INSERT INTO notices (id, organization_id, branch_id, title, body, audience, program_id, target_cohort_id, priority, is_pinned, expires_at, published_by)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)`,
        [
          id,
          req.tenantId,
          req.user!.branchId,
          data.title.trim(),
          data.body.trim(),
          effectiveAudience,
          effectiveProgramId,
          effectiveCohortId,
          data.priority || 'normal',
          data.isPinned ? 1 : 0,
          data.expiresAt || null,
          req.user!.id,
        ],
      );

      await db.run(
        `INSERT INTO notifications (id, organization_id, user_id, channel, category, title, message, reference_type, reference_id)
         VALUES ($1, $2, NULL, 'in_app', 'notice', $3, $4, 'notice', $5)`,
        [uuidv4(), req.tenantId, data.title.trim(), data.body.trim().slice(0, 140), id],
      );
    });

    res.status(201).json({ item: await getDb().queryOne('SELECT * FROM notices WHERE id = $1', [id]) });
  }),
);

communicationsRouter.delete(
  '/notices/:id',
  requirePermission('notices.manage', 'classwork.manage', 'academics.manage', 'students.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne<{ id: string; published_by: string | null }>(
      'SELECT id, published_by FROM notices WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Notice not found');
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (scopeCtx.isScoped && existing.published_by !== req.user!.id) {
      throw new NotFoundError('Notice not found');
    }
    await db.run('DELETE FROM notices WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    res.json({ deleted: true });
  }),
);

// Fee Due Reminders (SMS / Email / In-App simulation log)
communicationsRouter.post(
  '/fee-reminders',
  requirePermission('fees.reminders.send', 'fees.payments.collect'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      invoiceIds: z.array(z.string().min(1)).max(500).optional(),
      channel: z.enum(['in_app', 'sms_log', 'email_log', 'whatsapp']).optional(),
    });
    const data = schema.parse(req.body || {});
    const channel = data.channel || 'sms_log';

    const result = await withTransaction(async (db) => {
      let sql = `
        SELECT fi.id, fi.invoice_no, fi.due_date, fi.student_id,
               ROUND((fi.total_amount - fi.discount_amount + fi.fine_amount - fi.paid_amount)::numeric, 2)::double precision AS balance,
               s.first_name || ' ' || s.last_name AS student_name,
               s.phone AS student_phone,
               (SELECT sg.phone FROM student_guardians sg WHERE sg.student_id = s.id ORDER BY sg.is_primary DESC LIMIT 1) AS guardian_phone
        FROM fee_invoices fi
        JOIN students s ON s.id = fi.student_id
        WHERE fi.organization_id = ? AND fi.status IN ('unpaid', 'partial', 'overdue')
          AND (fi.total_amount - fi.discount_amount + fi.fine_amount - fi.paid_amount) > 0
      `;
      const params: unknown[] = [req.tenantId];
      if (data.invoiceIds && data.invoiceIds.length > 0) {
        sql += ` AND fi.id IN (${data.invoiceIds.map(() => '?').join(',')})`;
        params.push(...data.invoiceIds);
      }
      sql += ' ORDER BY fi.due_date ASC LIMIT 500';

      const targets = await db.query<{
        id: string;
        invoice_no: string;
        due_date: string;
        student_id: string;
        balance: number;
        student_name: string;
        student_phone: string | null;
        guardian_phone: string | null;
      }>(sql, params);

      const insSql = `
        INSERT INTO notifications (id, organization_id, user_id, channel, category, title, message, reference_type, reference_id)
        VALUES ($1, $2, NULL, $3, 'fee_reminder', $4, $5, 'fee_invoice', $6)
      `;

      for (const t of targets) {
        await db.run(insSql, [
          uuidv4(),
          req.tenantId,
          channel,
          `Fee Reminder: ${t.student_name} (${t.invoice_no})`,
          `Pending balance of ${t.balance} is due by ${t.due_date}.`,
          t.id,
        ]);
      }
      return targets;
    });

    let whatsappSent = 0;
    let whatsappSkipped = 0;
    if (channel === 'whatsapp' && result.length > 0) {
      const org = await getDb().queryOne<OrgPaymentConfig>(
        `SELECT name, upi_id, upi_payee_name, payment_gateway_provider,
                payment_gateway_key, payment_gateway_secret, payment_webhook_secret
         FROM organizations WHERE id = $1`,
        [req.tenantId],
      );
      for (const t of result) {
        const payLink = org
          ? createOrgUpiPaymentLink({
              organization: org,
              invoiceNumber: t.invoice_no,
              amountDue: t.balance,
              studentName: t.student_name,
            })
          : null;
        const payHint = payLink?.upiIntentUrl ? ` Pay via UPI: ${payLink.upiIntentUrl}` : '';
        const resWa = await sendOrgWhatsappMessage({
          organizationId: req.tenantId!,
          toPhone: t.guardian_phone || t.student_phone,
          recipientName: t.student_name,
          recipientType: t.guardian_phone ? 'guardian' : 'student',
          recipientId: t.student_id,
          eventType: 'fee_due_reminder',
          messageBody: `Fee Reminder (${org?.name || 'School'}): ${t.student_name}, Invoice ${t.invoice_no} has a due balance of INR ${t.balance.toFixed(2)} by ${t.due_date}.${payHint}`,
          sentBy: req.user!.id,
        });
        if (resWa.status === 'sent') whatsappSent++;
        else if (resWa.status === 'skipped') whatsappSkipped++;
      }
    }

    res.status(201).json({ remindersLogged: result.length, channel, whatsappSent, whatsappSkipped });
  }),
);

communicationsRouter.get(
  '/notifications',
  asyncHandler(async (req, res) => {
    const allowFees = canSeeFeeReminders(req.user);
    const feeFilter = allowFees ? '' : " AND n.category != 'fee_reminder'";
    const items = await getDb().query(
      `SELECT n.id, n.organization_id, n.user_id, n.channel, n.category, n.title, n.message,
              n.reference_type, n.reference_id, n.created_at,
              CASE
                WHEN n.user_id IS NOT NULL THEN n.is_read
                WHEN nr.user_id IS NOT NULL THEN 1
                ELSE 0
              END AS is_read
       FROM notifications n
       LEFT JOIN notification_reads nr
         ON nr.notification_id = n.id AND nr.user_id = $1
       WHERE n.organization_id = $2
         AND (n.user_id IS NULL OR n.user_id = $3)
         ${feeFilter}
       ORDER BY n.created_at DESC
       LIMIT 50`,
      [req.user!.id, req.tenantId, req.user!.id],
    );
    res.json({ items });
  }),
);

communicationsRouter.patch(
  '/notifications/:id/read',
  asyncHandler(async (req, res) => {
    const db = getDb();
    const row = await db.queryOne<{ id: string; user_id: string | null; category: string }>(
      `SELECT id, user_id, category
       FROM notifications
       WHERE id = $1 AND organization_id = $2 AND (user_id IS NULL OR user_id = $3)`,
      [req.params.id, req.tenantId, req.user!.id],
    );

    if (!row || (row.category === 'fee_reminder' && !canSeeFeeReminders(req.user))) {
      throw new NotFoundError('Notification not found');
    }

    if (row.user_id) {
      await db.run('UPDATE notifications SET is_read = 1 WHERE id = $1', [row.id]);
    } else {
      // Broadcast notifications track read state per user rather than globally mutating the shared row.
      await db.run('INSERT INTO notification_reads (notification_id, user_id) VALUES ($1, $2) ON CONFLICT DO NOTHING', [
        row.id,
        req.user!.id,
      ]);
    }
    res.json({ read: true });
  }),
);

// WhatsApp Broadcast for Occasions / Delays / Exams / Holidays + Delivery Logs
communicationsRouter.post(
  '/whatsapp/broadcast',
  requirePermission('notices.manage', 'fees.reminders.send'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      audience: z.enum(['all', 'students', 'employees', 'cohort']).default('all'),
      cohortId: z.string().optional().nullable(),
      eventType: z
        .enum(['delay', 'exam', 'republic_day', 'independence_day', 'annual_function', 'occasion', 'custom'])
        .default('custom'),
      title: z.string().min(2).max(160),
      message: z.string().min(3).max(2000),
      createNotice: z.boolean().default(true),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    await assertOrgScoped(db, 'academic_cohorts', data.cohortId ?? undefined, req.tenantId!, 'Cohort');

    if (data.createNotice) {
      const noticeId = uuidv4();
      await db.run(
        `INSERT INTO notices (id, organization_id, title, body, audience, target_cohort_id, priority, published_by)
         VALUES ($1, $2, $3, $4, $5, $6, 'important', $7)`,
        [
          noticeId,
          req.tenantId,
          data.title.trim(),
          data.message.trim(),
          data.audience,
          data.cohortId || null,
          req.user!.id,
        ],
      );
    }

    const recipients = new Map<string, { phone: string; name: string; type: 'student' | 'employee'; id: string }>();

    if (data.audience === 'all' || data.audience === 'students' || data.audience === 'cohort') {
      const stuRows = await db.query<{
        id: string;
        first_name: string;
        last_name: string;
        phone: string | null;
        guardian_phone: string | null;
      }>(
        data.audience === 'cohort' && data.cohortId
          ? `SELECT s.id, s.first_name, s.last_name, s.phone,
                    (SELECT sg.phone FROM student_guardians sg WHERE sg.student_id = s.id ORDER BY sg.is_primary DESC LIMIT 1) AS guardian_phone
             FROM students s WHERE s.organization_id = $1 AND s.cohort_id = $2 AND s.status = 'active' LIMIT 500`
          : `SELECT s.id, s.first_name, s.last_name, s.phone,
                    (SELECT sg.phone FROM student_guardians sg WHERE sg.student_id = s.id ORDER BY sg.is_primary DESC LIMIT 1) AS guardian_phone
             FROM students s WHERE s.organization_id = $1 AND s.status = 'active' LIMIT 500`,
        data.audience === 'cohort' && data.cohortId ? [req.tenantId, data.cohortId] : [req.tenantId],
      );
      for (const s of stuRows) {
        const phone = normalizeE164Phone(s.guardian_phone || s.phone);
        if (phone && !recipients.has(phone)) {
          recipients.set(phone, {
            phone,
            name: `${s.first_name} ${s.last_name}`.trim(),
            type: 'student',
            id: s.id,
          });
        }
      }
    }

    if (data.audience === 'all' || data.audience === 'employees') {
      const empRows = await db.query<{ id: string; first_name: string; last_name: string; phone: string | null }>(
        "SELECT id, first_name, last_name, phone FROM employees WHERE organization_id = $1 AND employment_status = 'active' LIMIT 500",
        [req.tenantId],
      );
      for (const e of empRows) {
        const phone = normalizeE164Phone(e.phone);
        if (phone && !recipients.has(phone)) {
          recipients.set(phone, {
            phone,
            name: `${e.first_name} ${e.last_name}`.trim(),
            type: 'employee',
            id: e.id,
          });
        }
      }
    }

    const fullMsg = `*${data.title.trim()}*\n${data.message.trim()}`;
    let sentCount = 0;
    let skippedCount = 0;
    let failedCount = 0;

    for (const r of recipients.values()) {
      const delivery = await sendOrgWhatsappMessage({
        organizationId: req.tenantId!,
        toPhone: r.phone,
        recipientName: r.name,
        recipientType: r.type,
        recipientId: r.id,
        eventType: `broadcast_${data.eventType}`,
        messageBody: fullMsg,
        sentBy: req.user!.id,
      });
      if (delivery.status === 'sent') sentCount++;
      else if (delivery.status === 'skipped') skippedCount++;
      else failedCount++;
    }

    res.status(201).json({
      totalTargets: recipients.size,
      sentCount,
      skippedCount,
      failedCount,
    });
  }),
);

communicationsRouter.get(
  '/whatsapp/logs',
  requirePermission('notices.manage', 'notices.view', 'fees.reminders.send'),
  asyncHandler(async (req, res) => {
    const items = await getDb().query(
      `SELECT wl.*, u.full_name AS sent_by_name
       FROM whatsapp_logs wl
       LEFT JOIN users u ON u.id = wl.sent_by
       WHERE wl.organization_id = $1
       ORDER BY wl.created_at DESC
       LIMIT 200`,
      [req.tenantId],
    );
    res.json({ items });
  }),
);
