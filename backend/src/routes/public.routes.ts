import { Router, type Request, type Response } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { getDb, withTransaction } from '../db/connection.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { AppError, ForbiddenError, NotFoundError } from '../utils/errors.js';
import { verifyPaymentWebhookSignature } from '../utils/payments.js';
import { buildAcademicCalendarPdf, buildReportCardPdf, verifyPublicDocToken } from '../utils/pdfEngine.js';
import { nextSequenceNo } from '../utils/validation.js';
import { sendOrgWhatsappMessage } from '../utils/whatsapp.js';

export const publicRouter = Router();

interface PublicOrgRow {
  id: string;
  name: string;
  code: string;
  short_name: string | null;
  crm_title: string;
  institution_type: string;
  primary_color: string;
  receipt_footer: string | null;
  email: string | null;
  phone: string | null;
  address: string | null;
  website: string | null;
  status: string;
  public_portal_enabled: number;
}

async function resolvePublicOrg(orgCode: string): Promise<PublicOrgRow> {
  const org = await getDb().queryOne<PublicOrgRow>(
    `SELECT id, name, code, short_name, crm_title, institution_type, primary_color,
            receipt_footer, email, phone, address, website, status, public_portal_enabled
     FROM organizations WHERE LOWER(code) = LOWER($1) LIMIT 1`,
    [orgCode.trim()],
  );
  if (!org || org.status !== 'active') throw new NotFoundError('School or college portal not found');
  if (Number(org.public_portal_enabled ?? 1) !== 1) {
    throw new ForbiddenError('Public portal is disabled for this institution');
  }
  return org;
}

// Signed public Calendar PDF endpoint (used by WhatsApp welcome messages & public portal)
publicRouter.get(
  '/calendar-pdf/:token',
  asyncHandler(async (req, res) => {
    const payload = verifyPublicDocToken(String(req.params.token));
    if (!payload || payload.kind !== 'calendar') {
      throw new ForbiddenError('Invalid or expired calendar PDF link');
    }
    const db = getDb();
    const [org, session, events] = await Promise.all([
      db.queryOne<{ name: string; receipt_footer: string | null }>(
        'SELECT name, receipt_footer FROM organizations WHERE id = $1',
        [payload.organizationId],
      ),
      payload.sessionId
        ? db.queryOne<{ name: string }>('SELECT name FROM academic_sessions WHERE id = $1 AND organization_id = $2', [
            payload.sessionId,
            payload.organizationId,
          ])
        : db.queryOne<{ name: string }>(
            'SELECT name FROM academic_sessions WHERE organization_id = $1 AND is_active = 1 LIMIT 1',
            [payload.organizationId],
          ),
      db.query<{
        title: string;
        event_type: string;
        start_date: string;
        end_date: string;
        is_holiday: number;
        description: string | null;
      }>(
        payload.sessionId
          ? `SELECT title, event_type, start_date, end_date, is_holiday, description
             FROM academic_calendar_events WHERE organization_id = $1 AND (session_id = $2 OR session_id IS NULL)
             ORDER BY start_date ASC`
          : `SELECT title, event_type, start_date, end_date, is_holiday, description
             FROM academic_calendar_events WHERE organization_id = $1 ORDER BY start_date ASC`,
        payload.sessionId ? [payload.organizationId, payload.sessionId] : [payload.organizationId],
      ),
    ]);
    if (!org) throw new NotFoundError('Organization not found');
    const buffer = await buildAcademicCalendarPdf({
      organizationName: org.name,
      sessionName: session?.name ?? null,
      footerText: org.receipt_footer ?? null,
      events,
    });
    res.setHeader('Content-Type', 'application/pdf');
    res.setHeader('Content-Disposition', 'inline; filename="academic-calendar.pdf"');
    res.send(buffer);
  }),
);

// Public Institution Overview (programs, upcoming events, public notices)
publicRouter.get(
  '/:orgCode',
  asyncHandler(async (req, res) => {
    const org = await resolvePublicOrg(String(req.params.orgCode));
    const db = getDb();
    const today = new Date().toISOString().slice(0, 10);

    const [programs, branches, sessions, events, notices] = await Promise.all([
      db.query(
        'SELECT id, name, code, program_kind FROM academic_programs WHERE organization_id = $1 ORDER BY name ASC',
        [org.id],
      ),
      db.query(
        'SELECT id, name, code, is_main, address, phone FROM branches WHERE organization_id = $1 ORDER BY is_main DESC, name ASC',
        [org.id],
      ),
      db.query(
        'SELECT id, name, is_active FROM academic_sessions WHERE organization_id = $1 ORDER BY start_date DESC LIMIT 5',
        [org.id],
      ),
      db.query(
        `SELECT id, title, event_type, start_date, end_date, is_holiday
         FROM academic_calendar_events
         WHERE organization_id = $1 AND end_date >= $2
         ORDER BY start_date ASC LIMIT 20`,
        [org.id, today],
      ),
      db.query(
        `SELECT id, title, body, priority, created_at
         FROM notices WHERE organization_id = $1 AND audience IN ('all', 'students')
         ORDER BY is_pinned DESC, created_at DESC LIMIT 10`,
        [org.id],
      ),
    ]);

    res.json({ organization: org, programs, branches, sessions, events, notices });
  }),
);

// Public Calendar PDF by orgCode
publicRouter.get(
  '/:orgCode/calendar-pdf',
  asyncHandler(async (req, res) => {
    const org = await resolvePublicOrg(String(req.params.orgCode));
    const db = getDb();
    const [session, events] = await Promise.all([
      db.queryOne<{ name: string }>(
        'SELECT name FROM academic_sessions WHERE organization_id = $1 AND is_active = 1 LIMIT 1',
        [org.id],
      ),
      db.query<{
        title: string;
        event_type: string;
        start_date: string;
        end_date: string;
        is_holiday: number;
        description: string | null;
      }>(
        'SELECT title, event_type, start_date, end_date, is_holiday, description FROM academic_calendar_events WHERE organization_id = $1 ORDER BY start_date ASC',
        [org.id],
      ),
    ]);
    const buffer = await buildAcademicCalendarPdf({
      organizationName: org.name,
      sessionName: session?.name ?? null,
      footerText: org.receipt_footer ?? null,
      events,
    });
    res.setHeader('Content-Type', 'application/pdf');
    res.setHeader('Content-Disposition', `inline; filename="${org.code}-academic-calendar.pdf"`);
    res.send(buffer);
  }),
);

// Public Online Admission Inquiry Submission (creates `online_portal` admission inquiry)
publicRouter.post(
  '/:orgCode/admissions',
  asyncHandler(async (req, res) => {
    const org = await resolvePublicOrg(String(req.params.orgCode));
    const schema = z.object({
      applicantName: z.string().min(2).max(160),
      phone: z.string().min(6).max(30),
      email: z.string().email().optional().or(z.literal('')),
      dob: z.string().optional(),
      gender: z.string().optional(),
      guardianName: z.string().optional(),
      guardianPhone: z.string().optional(),
      targetProgramId: z.string().optional().nullable(),
      address: z.string().optional(),
      previousInstitution: z.string().optional(),
      previousScore: z.string().optional(),
      notes: z.string().optional(),
    });
    const data = schema.parse(req.body);
    const db = getDb();

    let targetProgramId = data.targetProgramId || null;
    if (targetProgramId) {
      const p = await db.queryOne('SELECT id FROM academic_programs WHERE id = $1 AND organization_id = $2', [
        targetProgramId,
        org.id,
      ]);
      if (!p) targetProgramId = null;
    }

    const mainBranch = await db.queryOne<{ id: string }>(
      'SELECT id FROM branches WHERE organization_id = $1 ORDER BY is_main DESC LIMIT 1',
      [org.id],
    );
    const id = uuidv4();
    const inquiryNo = await nextSequenceNo(db, 'admission_inquiries', 'inquiry_no', org.id, 'INQ');

    await db.run(
      `INSERT INTO admission_inquiries (
         id, organization_id, branch_id, inquiry_no, applicant_name, phone, email,
         dob, gender, guardian_name, guardian_phone, target_program_id, address,
         previous_institution, previous_score, source, stage, notes
       ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, 'website', 'new', $16)`,
      [
        id,
        org.id,
        mainBranch?.id || null,
        inquiryNo,
        data.applicantName.trim(),
        data.phone.trim(),
        data.email?.trim() || null,
        data.dob?.trim() || null,
        data.gender?.trim() || null,
        data.guardianName?.trim() || null,
        data.guardianPhone?.trim() || null,
        targetProgramId,
        data.address?.trim() || null,
        data.previousInstitution?.trim() || null,
        data.previousScore?.trim() || null,
        data.notes?.trim() || null,
      ],
    );

    res.status(201).json({
      submitted: true,
      inquiryId: id,
      inquiryNo,
      organizationName: org.name,
    });
  }),
);

// Public Exam Results Lookup (strict Roll/Admission No + DOB privacy guard + optional PDF report card)
publicRouter.get(
  '/:orgCode/results',
  asyncHandler(async (req, res) => {
    const org = await resolvePublicOrg(String(req.params.orgCode));
    const q = z
      .object({
        rollNo: z.string().min(1).max(60),
        dob: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
        examId: z.string().optional(),
        format: z.enum(['json', 'pdf']).optional(),
      })
      .parse(req.query);

    const db = getDb();
    const stu = await db.queryOne<{
      id: string;
      first_name: string;
      last_name: string;
      admission_no: string;
      roll_no: string | null;
      dob: string | null;
      program_name: string | null;
    }>(
      `SELECT s.id, s.first_name, s.last_name, s.admission_no, s.roll_no, s.dob, p.name AS program_name
       FROM students s
       LEFT JOIN academic_programs p ON p.id = s.program_id
       WHERE s.organization_id = $1
         AND (LOWER(s.roll_no) = LOWER($2) OR LOWER(s.admission_no) = LOWER($2))
         AND s.dob = $3
       LIMIT 1`,
      [org.id, q.rollNo.trim(), q.dob],
    );
    if (!stu) {
      throw new NotFoundError('No student result found matching that Roll/Admission No and Date of Birth');
    }

    const marks = await db.query<{
      exam_id: string;
      exam_name: string;
      subject_name: string;
      max_marks: number;
      passing_marks: number;
      marks_obtained: number | null;
      is_absent: number;
      remarks: string | null;
    }>(
      q.examId
        ? `SELECT em.exam_id, e.name AS exam_name, sub.name AS subject_name,
                  em.max_marks, em.passing_marks, em.marks_obtained, em.is_absent, em.remarks
           FROM exam_marks em
           JOIN exams e ON e.id = em.exam_id
           JOIN subjects sub ON sub.id = em.subject_id
           WHERE em.organization_id = $1 AND em.student_id = $2 AND em.exam_id = $3
           ORDER BY sub.name ASC`
        : `SELECT em.exam_id, e.name AS exam_name, sub.name AS subject_name,
                  em.max_marks, em.passing_marks, em.marks_obtained, em.is_absent, em.remarks
           FROM exam_marks em
           JOIN exams e ON e.id = em.exam_id
           JOIN subjects sub ON sub.id = em.subject_id
           WHERE em.organization_id = $1 AND em.student_id = $2
           ORDER BY e.start_date DESC, sub.name ASC`,
      q.examId ? [org.id, stu.id, q.examId] : [org.id, stu.id],
    );

    if (q.format === 'pdf') {
      const targetExamId = q.examId || marks[0]?.exam_id;
      const examMarks = targetExamId ? marks.filter((m) => m.exam_id === targetExamId) : marks;
      const buffer = await buildReportCardPdf({
        organizationName: org.name,
        examName: examMarks[0]?.exam_name || 'Examination Report Card',
        studentName: `${stu.first_name} ${stu.last_name}`.trim(),
        admissionNo: stu.admission_no,
        rollNumber: stu.roll_no,
        programName: stu.program_name,
        rows: examMarks.map((m) => ({
          subjectName: m.subject_name,
          maxMarks: m.max_marks,
          passingMarks: m.passing_marks,
          marksObtained: m.marks_obtained,
          isAbsent: m.is_absent,
          remarks: m.remarks,
        })),
      });
      res.setHeader('Content-Type', 'application/pdf');
      res.setHeader('Content-Disposition', `inline; filename="${stu.admission_no}_report_card.pdf"`);
      res.send(buffer);
      return;
    }

    res.json({
      student: {
        name: `${stu.first_name} ${stu.last_name}`.trim(),
        admissionNo: stu.admission_no,
        rollNo: stu.roll_no,
        programName: stu.program_name,
      },
      marks,
    });
  }),
);

// Per-Organization Payment Webhook with HMAC Signature Verification & Replay Protection
publicRouter.post(
  '/webhooks/payment/:orgId',
  asyncHandler(async (req, res) => {
    const db = getDb();
    const org = await db.queryOne<{
      id: string;
      name: string;
      payment_gateway_provider: string;
      payment_webhook_secret: string | null;
    }>(
      'SELECT id, name, payment_gateway_provider, payment_webhook_secret FROM organizations WHERE id = $1',
      [req.params.orgId],
    );
    if (!org) throw new NotFoundError('Organization not found');
    if (!org.payment_webhook_secret) {
      throw new ForbiddenError('Payment webhook secret is not configured for this institution');
    }

    const rawBody = (req as Request & { rawBody?: string }).rawBody || JSON.stringify(req.body || {});
    const signature =
      (req.headers['x-razorpay-signature'] as string | undefined) ||
      (req.headers['x-webhook-signature'] as string | undefined) ||
      (req.headers['x-signature'] as string | undefined);
    const timestamp = req.headers['x-webhook-timestamp'] as string | undefined;

    if (!verifyPaymentWebhookSignature({ rawBody, signature, secret: org.payment_webhook_secret, timestamp })) {
      throw new ForbiddenError('Invalid payment webhook signature');
    }

    const bodySchema = z.object({
      externalPaymentId: z.string().min(2).max(160),
      invoiceNo: z.string().min(1).max(80).optional(),
      invoiceId: z.string().min(1).max(80).optional(),
      amountPaid: z.number().positive().max(10000000),
      paymentMode: z.enum(['upi', 'online', 'card', 'bank_transfer']).default('upi'),
      referenceNo: z.string().max(120).optional(),
    });
    const data = bodySchema.parse(req.body);
    if (!data.invoiceNo && !data.invoiceId) {
      throw new AppError('invoiceNo or invoiceId is required', 400, 'INVOICE_REQUIRED');
    }

    const result = await withTransaction(async (tx) => {
      const replay = await tx.queryOne(
        'SELECT id FROM payment_webhook_events WHERE organization_id = $1 AND external_payment_id = $2',
        [org.id, data.externalPaymentId],
      );
      if (replay) {
        return { duplicate: true, receiptNo: null, studentPhone: null, studentName: null, invoiceNo: null };
      }

      const inv = await tx.queryOne<{
        id: string;
        student_id: string;
        invoice_no: string;
        total_amount: number;
        discount_amount: number;
        fine_amount: number;
        paid_amount: number;
      }>(
        data.invoiceId
          ? 'SELECT * FROM fee_invoices WHERE id = $1 AND organization_id = $2'
          : 'SELECT * FROM fee_invoices WHERE LOWER(invoice_no) = LOWER($1) AND organization_id = $2',
        [data.invoiceId || data.invoiceNo, org.id],
      );
      if (!inv) throw new NotFoundError('Fee invoice not found');

      const receiptNo = await nextSequenceNo(tx, 'fee_payments', 'receipt_no', org.id, 'RCP');
      const paymentDate = new Date().toISOString();
      const dbMode = data.paymentMode === 'online' ? 'upi' : data.paymentMode;

      await tx.run(
        `INSERT INTO fee_payments (
           id, organization_id, invoice_id, student_id, receipt_no, amount,
           payment_mode, transaction_ref, paid_at
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
        [
          uuidv4(),
          org.id,
          inv.id,
          inv.student_id,
          receiptNo,
          data.amountPaid,
          dbMode,
          data.referenceNo || data.externalPaymentId,
          paymentDate,
        ],
      );

      const newPaid = Number(inv.paid_amount) + data.amountPaid;
      const netTotal = Math.max(0, Number(inv.total_amount) - Number(inv.discount_amount) + Number(inv.fine_amount));
      const newStatus = newPaid >= netTotal ? 'paid' : 'partial';

      await tx.run(
        `UPDATE fee_invoices SET paid_amount = $1, status = $2
         WHERE id = $3`,
        [newPaid, newStatus, inv.id],
      );

      await tx.run(
        `INSERT INTO payment_webhook_events (id, organization_id, provider, external_payment_id, invoice_id, amount_paid)
         VALUES ($1, $2, $3, $4, $5, $6)`,
        [uuidv4(), org.id, org.payment_gateway_provider || 'upi_intent', data.externalPaymentId, inv.id, data.amountPaid],
      );

      const stu = await tx.queryOne<{
        first_name: string;
        last_name: string;
        phone: string | null;
        guardian_phone: string | null;
      }>(
        `SELECT s.first_name, s.last_name, s.phone,
                (SELECT sg.phone FROM student_guardians sg WHERE sg.student_id = s.id ORDER BY sg.is_primary DESC LIMIT 1) AS guardian_phone
         FROM students s WHERE s.id = $1`,
        [inv.student_id],
      );

      return {
        duplicate: false,
        receiptNo,
        invoiceNo: inv.invoice_no,
        studentName: stu ? `${stu.first_name} ${stu.last_name}`.trim() : 'Student',
        studentPhone: stu?.guardian_phone || stu?.phone || null,
        studentId: inv.student_id,
      };
    });

    if (!result.duplicate && result.studentPhone && result.receiptNo) {
      await sendOrgWhatsappMessage({
        organizationId: org.id,
        toPhone: result.studentPhone,
        recipientName: result.studentName,
        recipientType: 'student',
        recipientId: result.studentId,
        eventType: 'fee_payment_receipt',
        messageBody: `Payment Received (${org.name}): Thank you! Receipt ${result.receiptNo} for Invoice ${result.invoiceNo} (INR ${data.amountPaid.toFixed(2)}) is confirmed.`,
      }).catch(() => null);
    }

    res.json({ ok: true, ...result });
  }),
);

/**
 * Lightweight SSR HTML Public Portal (`/portal/:orgCode`) for Online Admissions, Calendar & Results.
 */
export const renderPublicPortalPage = asyncHandler(async (req: Request, res: Response) => {
  const org = await resolvePublicOrg(String(req.params.orgCode));
  const escapeHtml = (s: string) =>
    s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c] || c));
  const safeCode = encodeURIComponent(org.code);

  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.send(`<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>${escapeHtml(org.name)} — Official Portal</title>
  <style>
    body{margin:0;font-family:system-ui,-apple-system,sans-serif;background:#111827;color:#F8FAFC;line-height:1.5}
    .wrap{max-width:960px;margin:0 auto;padding:24px 16px}
    .hero{background:#1E293B;border:1px solid #334155;border-radius:16px;padding:24px;margin-bottom:20px}
    .badge{display:inline-block;background:#A3E635;color:#111827;font-weight:700;padding:4px 10px;border-radius:999px;font-size:12px}
    .grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:16px}
    .card{background:#1E293B;border:1px solid #334155;border-radius:12px;padding:18px}
    input,select,textarea{width:100%;box-sizing:border-box;padding:10px;margin:6px 0 12px;border-radius:8px;border:1px solid #475569;background:#0F172A;color:#F8FAFC}
    button,.btn{display:inline-block;background:#A3E635;color:#111827;font-weight:700;border:none;border-radius:8px;padding:10px 16px;cursor:pointer;text-decoration:none}
    .muted{color:#94A3B8;font-size:14px}
    ul{padding-left:18px}
  </style>
</head>
<body>
  <div class="wrap">
    <div class="hero">
      <span class="badge">${escapeHtml(org.code)}</span>
      <h1>${escapeHtml(org.name)}</h1>
      <p class="muted">${escapeHtml(org.address || '')} ${org.phone ? '• ' + escapeHtml(org.phone) : ''}</p>
      <a class="btn" href="/api/v1/public/${safeCode}/calendar-pdf" target="_blank">Download Academic Calendar PDF</a>
    </div>
    <div class="grid">
      <div class="card">
        <h3>Online Admission Inquiry</h3>
        <form id="admForm">
          <input name="applicantName" placeholder="Student Full Name *" required />
          <input name="phone" placeholder="Mobile / WhatsApp No *" required />
          <input name="guardianName" placeholder="Parent / Guardian Name" />
          <select name="targetProgramId" id="progSelect"><option value="">Select Class / Program</option></select>
          <textarea name="notes" placeholder="Previous school or notes" rows="2"></textarea>
          <button type="submit">Submit Admission Inquiry</button>
          <p id="admMsg" class="muted"></p>
        </form>
      </div>
      <div class="card">
        <h3>Exam Result Lookup</h3>
        <form id="resForm">
          <input name="rollNo" placeholder="Roll No or Admission No *" required />
          <input name="dob" type="date" required />
          <button type="submit">View Result</button>
        </form>
        <div id="resOut" class="muted" style="margin-top:10px"></div>
      </div>
      <div class="card">
        <h3>Notice Board</h3>
        <ul id="noticeList"><li class="muted">Loading notices...</li></ul>
      </div>
      <div class="card">
        <h3>Upcoming Academic Events</h3>
        <ul id="eventList"><li class="muted">Loading events...</li></ul>
      </div>
    </div>
  </div>
  <script>
    const code = ${JSON.stringify(org.code)};
    fetch('/api/v1/public/' + encodeURIComponent(code)).then(r => r.json()).then(d => {
      const sel = document.getElementById('progSelect');
      (d.programs || []).forEach(p => { const o = document.createElement('option'); o.value = p.id; o.textContent = p.name; sel.appendChild(o); });
      document.getElementById('noticeList').innerHTML = (d.notices || []).map(n => '<li><b>' + n.title + '</b>: ' + n.body + '</li>').join('') || '<li>No notices</li>';
      document.getElementById('eventList').innerHTML = (d.events || []).slice(0,8).map(e => '<li><b>' + e.start_date + '</b> — ' + e.title + '</li>').join('') || '<li>No upcoming events</li>';
    });
    document.getElementById('admForm').addEventListener('submit', async e => {
      e.preventDefault();
      const fd = Object.fromEntries(new FormData(e.target).entries());
      const res = await fetch('/api/v1/public/' + encodeURIComponent(code) + '/admissions', { method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify(fd) });
      const data = await res.json();
      document.getElementById('admMsg').textContent = res.ok ? 'Submitted! Inquiry No: ' + data.inquiryNo : (data.error?.message || 'Submission failed');
      if (res.ok) e.target.reset();
    });
    document.getElementById('resForm').addEventListener('submit', async e => {
      e.preventDefault();
      const fd = new FormData(e.target);
      const q = new URLSearchParams({ rollNo: fd.get('rollNo'), dob: fd.get('dob') });
      const res = await fetch('/api/v1/public/' + encodeURIComponent(code) + '/results?' + q.toString());
      const data = await res.json();
      const out = document.getElementById('resOut');
      if (!res.ok) { out.textContent = data.error?.message || 'Result not found'; return; }
      const rows = (data.marks || []).map(m => '<li>' + m.subject_name + ': ' + (m.is_absent ? 'AB' : (m.marks_obtained + '/' + m.max_marks)) + '</li>').join('');
      out.innerHTML = '<b>' + data.student.name + '</b><ul>' + (rows || '<li>No published marks yet</li>') + '</ul><a class="btn" href="/api/v1/public/' + encodeURIComponent(code) + '/results?' + q.toString() + '&format=pdf" target="_blank">Download Report Card PDF</a>';
    });
  </script>
</body>
</html>`);
});
