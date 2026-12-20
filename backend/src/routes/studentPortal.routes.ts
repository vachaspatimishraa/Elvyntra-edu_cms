import { Router, type Request } from 'express';
import { z } from 'zod';
import { getDb } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requireRoles } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { NotFoundError } from '../utils/errors.js';
import { createOrgUpiPaymentLink, type OrgPaymentConfig } from '../utils/payments.js';
import { buildAcademicCalendarPdf } from '../utils/pdfEngine.js';
import { programDisplaySql } from '../utils/validation.js';

export const studentPortalRouter = Router();
studentPortalRouter.use(requireAuth, requireTenant, requireRoles('student'));

interface StudentPortalRow {
  id: string;
  organization_id: string;
  branch_id: string | null;
  session_id: string | null;
  program_id: string | null;
  cohort_id: string | null;
  academic_year: string | null;
  semester: string | null;
  admission_no: string;
  roll_no: string | null;
  first_name: string;
  last_name: string;
  dob: string | null;
  gender: string | null;
  blood_group: string | null;
  email: string | null;
  phone: string | null;
  status: string;
  program_name: string | null;
  cohort_name: string | null;
  branch_name: string | null;
  session_name: string | null;
}

/**
 * Strictly derives the logged-in student record from `req.user.id` and `req.tenantId`.
 */
async function resolveOwnStudent(req: Request): Promise<StudentPortalRow> {
  const row = await getDb().queryOne<StudentPortalRow>(
    `SELECT s.*,
            ${programDisplaySql('p')} AS program_name,
            c.name AS cohort_name,
            b.name AS branch_name,
            ses.name AS session_name
     FROM students s
     LEFT JOIN academic_programs p ON p.id = s.program_id
     LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
     LEFT JOIN branches b ON b.id = s.branch_id
     LEFT JOIN academic_sessions ses ON ses.id = s.session_id
     WHERE s.user_id = $1 AND s.organization_id = $2
     LIMIT 1`,
    [req.user!.id, req.tenantId],
  );
  if (!row) {
    throw new NotFoundError('No student profile is linked to this login account');
  }
  return row;
}

studentPortalRouter.get(
  '/me',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    const db = getDb();
    const today = new Date().toISOString().slice(0, 10);

    const [attRows, feeRow, pendingHomeworkRow, upcomingEvents, nextExam] = await Promise.all([
      db.query<{ status: string }>(
        'SELECT status FROM student_attendance WHERE organization_id = $1 AND student_id = $2',
        [req.tenantId, stu.id],
      ),
      db.queryOne<{ pending_amount: number; next_due_date: string | null }>(
        `SELECT COALESCE(SUM(total_amount - discount_amount + fine_amount - paid_amount), 0)::double precision AS pending_amount,
                MIN(due_date) AS next_due_date
         FROM fee_invoices
         WHERE organization_id = $1 AND student_id = $2 AND status IN ('unpaid', 'partial', 'overdue')`,
        [req.tenantId, stu.id],
      ),
      stu.program_id
        ? db.queryOne<{ cnt: number }>(
            `SELECT COUNT(*)::int AS cnt
             FROM class_resources cr
             LEFT JOIN student_resource_completions src
               ON src.resource_id = cr.id AND src.student_id = $1
             WHERE cr.organization_id = $2
               AND cr.program_id = $3
               AND (cr.cohort_id IS NULL OR cr.cohort_id = $4)
               AND cr.resource_type IN ('homework', 'assignment')
               AND src.completed_at IS NULL`,
            [stu.id, req.tenantId, stu.program_id, stu.cohort_id || ''],
          )
        : Promise.resolve({ cnt: 0 }),
      db.query(
        `SELECT id, title, event_type, start_date, end_date, is_holiday
         FROM academic_calendar_events
         WHERE organization_id = $1 AND end_date >= $2
         ORDER BY start_date ASC LIMIT 5`,
        [req.tenantId, today],
      ),
      stu.program_id
        ? db.queryOne(
            `SELECT id, name, exam_type, start_date, end_date
             FROM exams
             WHERE organization_id = $1 AND program_id = $2 AND end_date >= $3
             ORDER BY start_date ASC LIMIT 1`,
            [req.tenantId, stu.program_id, today],
          )
        : Promise.resolve(null),
    ]);

    let present = 0;
    let absent = 0;
    let leave = 0;
    let halfDay = 0;
    for (const r of attRows) {
      if (r.status === 'present' || r.status === 'late') present++;
      else if (r.status === 'absent') absent++;
      else if (r.status === 'leave') leave++;
      else if (r.status === 'half_day') halfDay++;
    }
    const marked = attRows.length;
    const attendancePct = marked > 0 ? Math.round(((present + halfDay * 0.5) / marked) * 1000) / 10 : 0;

    res.json({
      student: stu,
      qrPayload: `ELVYNTRA-STU:${req.tenantId}:${stu.admission_no}`,
      summary: {
        attendancePct,
        presentDays: present,
        absentDays: absent,
        leaveDays: leave,
        totalMarkedDays: marked,
        pendingFeeAmount: feeRow?.pending_amount ?? 0,
        nextFeeDueDate: feeRow?.next_due_date ?? null,
        pendingHomeworkCount: pendingHomeworkRow?.cnt ?? 0,
      },
      upcomingEvents,
      nextExam: nextExam ?? null,
    });
  }),
);

studentPortalRouter.get(
  '/attendance',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    const month =
      typeof req.query.month === 'string' && /^\d{4}-\d{2}$/.test(req.query.month) ? req.query.month : null;
    const items = await getDb().query<{
      id: string;
      attendance_date: string;
      status: string;
      remarks: string | null;
    }>(
      month
        ? `SELECT id, attendance_date, status, remarks
           FROM student_attendance
           WHERE organization_id = $1 AND student_id = $2 AND substr(attendance_date, 1, 7) = $3
           ORDER BY attendance_date DESC`
        : `SELECT id, attendance_date, status, remarks
           FROM student_attendance
           WHERE organization_id = $1 AND student_id = $2
           ORDER BY attendance_date DESC LIMIT 120`,
      month ? [req.tenantId, stu.id, month] : [req.tenantId, stu.id],
    );

    let present = 0;
    let absent = 0;
    let leave = 0;
    let halfDay = 0;
    for (const r of items) {
      if (r.status === 'present' || r.status === 'late') present++;
      else if (r.status === 'absent') absent++;
      else if (r.status === 'leave') leave++;
      else if (r.status === 'half_day') halfDay++;
    }
    const total = items.length;
    const percentage = total > 0 ? Math.round(((present + halfDay * 0.5) / total) * 1000) / 10 : 0;

    res.json({
      student: { id: stu.id, admissionNo: stu.admission_no, fullName: `${stu.first_name} ${stu.last_name}`.trim() },
      summary: { present, absent, leave, halfDay, total, percentage },
      items,
    });
  }),
);

studentPortalRouter.get(
  '/timetable',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    if (!stu.program_id) {
      res.json({ items: [] });
      return;
    }
    const items = await getDb().query(
      `SELECT ts.*,
              sub.name AS subject_name, sub.code AS subject_code,
              e.first_name || ' ' || e.last_name AS teacher_name
       FROM timetable_slots ts
       JOIN academic_cohorts ac ON ac.id = ts.cohort_id
       LEFT JOIN subjects sub ON sub.id = ts.subject_id
       LEFT JOIN employees e ON e.id = ts.teacher_id
       WHERE ts.organization_id = $1
         AND ac.program_id = $2
         AND ($3 = '' OR ts.cohort_id = $3)
       ORDER BY ts.day_of_week ASC, ts.start_time ASC`,
      [req.tenantId, stu.program_id, stu.cohort_id || ''],
    );
    res.json({ items });
  }),
);

studentPortalRouter.get(
  '/fees',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    const db = getDb();
    const [org, invoices, payments] = await Promise.all([
      db.queryOne<OrgPaymentConfig>(
        `SELECT name, upi_id, upi_payee_name, payment_gateway_provider,
                payment_gateway_key, payment_gateway_secret, payment_webhook_secret
         FROM organizations WHERE id = $1`,
        [req.tenantId],
      ),
      db.query<{
        id: string;
        invoice_no: string;
        title: string;
        due_date: string;
        total_amount: number;
        discount_amount: number;
        fine_amount: number;
        paid_amount: number;
        status: string;
      }>(
        `SELECT id, invoice_no, title, due_date, total_amount, discount_amount, fine_amount, paid_amount, status
         FROM fee_invoices
         WHERE organization_id = $1 AND student_id = $2
         ORDER BY due_date DESC`,
        [req.tenantId, stu.id],
      ),
      db.query(
        `SELECT fp.*, fi.invoice_no
         FROM fee_payments fp
         JOIN fee_invoices fi ON fi.id = fp.invoice_id
         WHERE fp.organization_id = $1 AND fp.student_id = $2
         ORDER BY fp.paid_at DESC`,
        [req.tenantId, stu.id],
      ),
    ]);

    const studentName = `${stu.first_name} ${stu.last_name}`.trim();
    const enrichedInvoices = invoices.map((inv) => {
      const balance = Math.max(
        0,
        Number(inv.total_amount) - Number(inv.discount_amount) + Number(inv.fine_amount) - Number(inv.paid_amount),
      );
      const paymentLink =
        org && balance > 0
          ? createOrgUpiPaymentLink({
              organization: org,
              invoiceNumber: inv.invoice_no,
              amountDue: balance,
              studentName,
            })
          : null;
      return { ...inv, balance, paymentLink };
    });

    res.json({ invoices: enrichedInvoices, payments });
  }),
);

studentPortalRouter.get(
  '/exams',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    const db = getDb();
    const [exams, admitCards, marks] = await Promise.all([
      stu.program_id
        ? db.query(
            `SELECT e.*,
                    (SELECT json_agg(row_to_json(t)) FROM (
                      SELECT ets.id, ets.exam_date, ets.start_time, ets.end_time, ets.room_no, ets.max_marks,
                             sub.name AS subject_name, sub.code AS subject_code
                      FROM exam_timetable_slots ets
                      LEFT JOIN subjects sub ON sub.id = ets.subject_id
                      WHERE ets.exam_id = e.id
                      ORDER BY ets.exam_date ASC, ets.start_time ASC
                    ) t) AS slots
             FROM exams e
             WHERE e.organization_id = $1 AND e.program_id = $2
             ORDER BY e.start_date DESC`,
            [req.tenantId, stu.program_id],
          )
        : Promise.resolve([]),
      db.query(
        `SELECT ac.*, e.name AS exam_name, e.start_date, e.end_date
         FROM admit_cards ac
         JOIN exams e ON e.id = ac.exam_id
         WHERE ac.organization_id = $1 AND ac.student_id = $2 AND ac.status = 'issued'
         ORDER BY ac.issued_at DESC`,
        [req.tenantId, stu.id],
      ),
      db.query(
        `SELECT em.*, e.name AS exam_name, sub.name AS subject_name, sub.code AS subject_code
         FROM exam_marks em
         JOIN exams e ON e.id = em.exam_id
         JOIN subjects sub ON sub.id = em.subject_id
         WHERE em.organization_id = $1 AND em.student_id = $2 AND COALESCE(em.status, 'published') = 'published'
         ORDER BY e.start_date DESC, sub.name ASC`,
        [req.tenantId, stu.id],
      ),
    ]);

    res.json({ exams, admitCards, marks });
  }),
);

studentPortalRouter.get(
  '/calendar',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    const items = await getDb().query(
      stu.session_id
        ? `SELECT * FROM academic_calendar_events
           WHERE organization_id = $1 AND (session_id = $2 OR session_id IS NULL)
           ORDER BY start_date ASC`
        : `SELECT * FROM academic_calendar_events
           WHERE organization_id = $1
           ORDER BY start_date ASC`,
      stu.session_id ? [req.tenantId, stu.session_id] : [req.tenantId],
    );
    res.json({ items });
  }),
);

studentPortalRouter.get(
  '/calendar/pdf',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    const db = getDb();
    const [org, events] = await Promise.all([
      db.queryOne<{ name: string; receipt_footer: string | null }>(
        'SELECT name, receipt_footer FROM organizations WHERE id = $1',
        [req.tenantId],
      ),
      db.query<{
        title: string;
        event_type: string;
        start_date: string;
        end_date: string;
        is_holiday: number;
        description: string | null;
      }>(
        stu.session_id
          ? `SELECT title, event_type, start_date, end_date, is_holiday, description
             FROM academic_calendar_events WHERE organization_id = $1 AND (session_id = $2 OR session_id IS NULL)
             ORDER BY start_date ASC`
          : `SELECT title, event_type, start_date, end_date, is_holiday, description
             FROM academic_calendar_events WHERE organization_id = $1
             ORDER BY start_date ASC`,
        stu.session_id ? [req.tenantId, stu.session_id] : [req.tenantId],
      ),
    ]);

    const buffer = await buildAcademicCalendarPdf({
      organizationName: org?.name || 'Institution',
      sessionName: stu.session_name,
      footerText: org?.receipt_footer ?? null,
      events,
    });
    res.setHeader('Content-Type', 'application/pdf');
    res.setHeader('Content-Disposition', 'inline; filename="academic-calendar.pdf"');
    res.send(buffer);
  }),
);

studentPortalRouter.get(
  '/classwork',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    if (!stu.program_id) {
      res.json({ items: [] });
      return;
    }
    const resourceType = typeof req.query.resourceType === 'string' ? req.query.resourceType : null;
    const subjectId = typeof req.query.subjectId === 'string' ? req.query.subjectId : null;

    const clauses = [
      'cr.organization_id = $1',
      'cr.program_id = $2',
      '(cr.cohort_id IS NULL OR cr.cohort_id = $3)',
    ];
    const params: unknown[] = [req.tenantId, stu.program_id, stu.cohort_id || ''];
    if (resourceType) {
      params.push(resourceType);
      clauses.push(`cr.resource_type = $${params.length}`);
    }
    if (subjectId) {
      params.push(subjectId);
      clauses.push(`cr.subject_id = $${params.length}`);
    }

    const items = await getDb().query(
      `SELECT cr.*,
              sub.name AS subject_name, sub.code AS subject_code,
              u.full_name AS posted_by_name,
              CASE WHEN src.completed_at IS NOT NULL THEN 1 ELSE 0 END AS is_completed,
              src.completed_at
       FROM class_resources cr
       LEFT JOIN subjects sub ON sub.id = cr.subject_id
       LEFT JOIN users u ON u.id = cr.posted_by
       LEFT JOIN student_resource_completions src
         ON src.resource_id = cr.id AND src.student_id = $${params.length + 1}
       WHERE ${clauses.join(' AND ')}
         AND NOT EXISTS (
           SELECT 1 FROM student_hidden_resources shr
           WHERE shr.resource_id = cr.id AND shr.student_id = $${params.length + 1}
         )
       ORDER BY cr.created_at DESC
       LIMIT 200`,
      [...params, stu.id],
    );
    res.json({ items });
  }),
);

// Per-student delete/hide for a single homework/notes item (never affects other students)
studentPortalRouter.delete(
  '/classwork/:id',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    const db = getDb();
    const resource = await db.queryOne<{ id: string }>(
      `SELECT id FROM class_resources
       WHERE id = $1 AND organization_id = $2 AND program_id = $3
         AND (cohort_id IS NULL OR cohort_id = $4)`,
      [req.params.id, req.tenantId, stu.program_id || '', stu.cohort_id || ''],
    );
    if (!resource) throw new NotFoundError('Homework or resource not found for your class');
    await db.run(
      'INSERT INTO student_hidden_resources (student_id, resource_id) VALUES ($1, $2) ON CONFLICT (student_id, resource_id) DO NOTHING',
      [stu.id, resource.id],
    );
    res.json({ hidden: true, resourceId: resource.id });
  }),
);

// Per-student delete/hide ALL visible homework/notes items for this student ID only
studentPortalRouter.delete(
  '/classwork',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    const db = getDb();
    if (!stu.program_id) {
      res.json({ hiddenCount: 0 });
      return;
    }
    const rows = await db.query<{ id: string }>(
      `SELECT id FROM class_resources
       WHERE organization_id = $1 AND program_id = $2
         AND (cohort_id IS NULL OR cohort_id = $3)`,
      [req.tenantId, stu.program_id, stu.cohort_id || ''],
    );
    for (const r of rows) {
      await db.run(
        'INSERT INTO student_hidden_resources (student_id, resource_id) VALUES ($1, $2) ON CONFLICT (student_id, resource_id) DO NOTHING',
        [stu.id, r.id],
      );
    }
    res.json({ hiddenCount: rows.length });
  }),
);

studentPortalRouter.post(
  '/classwork/:id/complete',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    const { completed } = z.object({ completed: z.boolean().default(true) }).parse(req.body || {});
    const db = getDb();

    const resource = await db.queryOne<{ id: string }>(
      `SELECT id FROM class_resources
       WHERE id = $1 AND organization_id = $2 AND program_id = $3
         AND (cohort_id IS NULL OR cohort_id = $4)`,
      [req.params.id, req.tenantId, stu.program_id || '', stu.cohort_id || ''],
    );
    if (!resource) throw new NotFoundError('Homework or resource not found for your class');

    if (completed) {
      await db.run(
        `INSERT INTO student_resource_completions (resource_id, student_id)
         VALUES ($1, $2) ON CONFLICT (resource_id, student_id) DO NOTHING`,
        [resource.id, stu.id],
      );
    } else {
      await db.run('DELETE FROM student_resource_completions WHERE resource_id = $1 AND student_id = $2', [
        resource.id,
        stu.id,
      ]);
    }
    res.json({ resourceId: resource.id, completed });
  }),
);

studentPortalRouter.get(
  '/notices',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    const db = getDb();
    const userRow = await db.queryOne<{ notices_last_seen_at: string | null }>(
      'SELECT notices_last_seen_at FROM users WHERE id = $1',
      [req.user!.id],
    );
    const lastSeenAt = userRow?.notices_last_seen_at ?? null;
    const items = await db.query<{ id: string; created_at: string; [key: string]: unknown }>(
      `SELECT n.id, n.title, n.body, n.audience, n.priority, n.is_pinned, n.created_at,
              u.full_name AS published_by_name, c.name AS target_cohort_name, p.name AS program_name
       FROM notices n
       LEFT JOIN users u ON u.id = n.published_by
       LEFT JOIN academic_cohorts c ON c.id = n.target_cohort_id
       LEFT JOIN academic_programs p ON p.id = n.program_id
       WHERE n.organization_id = $1
         AND (
           n.audience IN ('all', 'students')
           OR (n.audience = 'program' AND n.program_id = $2)
           OR (n.audience = 'cohort' AND n.target_cohort_id = $3)
         )
         AND NOT EXISTS (
           SELECT 1 FROM user_hidden_notices uhn
           WHERE uhn.user_id = $4 AND uhn.notice_id = n.id
         )
       ORDER BY n.is_pinned DESC, n.created_at DESC
       LIMIT 50`,
      [req.tenantId, stu.program_id || '', stu.cohort_id || '', req.user!.id],
    );
    const unreadCount = lastSeenAt
      ? items.filter((n) => String(n.created_at || '') > lastSeenAt).length
      : items.length;
    res.json({ items, unreadCount, lastSeenAt });
  }),
);

studentPortalRouter.post(
  '/notices/mark-seen',
  asyncHandler(async (req, res) => {
    const nowIso = new Date().toISOString();
    await getDb().run('UPDATE users SET notices_last_seen_at = $1 WHERE id = $2', [nowIso, req.user!.id]);
    res.json({ unreadCount: 0, lastSeenAt: nowIso });
  }),
);

studentPortalRouter.delete(
  '/notices/dismiss-all',
  asyncHandler(async (req, res) => {
    const stu = await resolveOwnStudent(req);
    const db = getDb();
    const rows = await db.query<{ id: string }>(
      `SELECT n.id FROM notices n
       WHERE n.organization_id = $1
         AND (
           n.audience IN ('all', 'students')
           OR (n.audience = 'program' AND n.program_id = $2)
           OR (n.audience = 'cohort' AND n.target_cohort_id = $3)
         )`,
      [req.tenantId, stu.program_id || '', stu.cohort_id || ''],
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

studentPortalRouter.delete(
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
