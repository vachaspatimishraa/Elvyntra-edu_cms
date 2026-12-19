import crypto from 'node:crypto';
import { Router } from 'express';
import { env } from '../config/env.js';
import { getDb } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { ForbiddenError } from '../utils/errors.js';
import { createOrgUpiPaymentLink, type OrgPaymentConfig } from '../utils/payments.js';
import { sendOrgWhatsappMessage } from '../utils/whatsapp.js';

export const cronRouter = Router();

/**
 * Triggered externally (e.g. GitHub Actions / Render Cron / Uptime job) via `x-cron-secret`
 * OR interactively by a `super_admin` user. Runs daily absent-alert & upcoming fee reminders.
 */
cronRouter.post(
  '/daily-automations',
  asyncHandler(async (req, res, next) => {
    const incomingSecret = typeof req.headers['x-cron-secret'] === 'string' ? req.headers['x-cron-secret'].trim() : '';
    const configuredSecret = process.env.CRON_SECRET?.trim() || env.jwtSecret;
    const a = Buffer.from(incomingSecret);
    const b = Buffer.from(configuredSecret);
    if (incomingSecret && a.length === b.length && crypto.timingSafeEqual(a, b)) {
      return next();
    }
    return requireAuth(req, res, () => {
      if (req.user?.role !== 'super_admin') {
        next(new ForbiddenError('Valid cron secret or Super Admin session required'));
        return;
      }
      next();
    });
  }),
  asyncHandler(async (_req, res) => {
    const db = getDb();
    const today = new Date().toISOString().slice(0, 10);
    const in3Days = new Date(Date.now() + 3 * 86400000).toISOString().slice(0, 10);

    const orgs = await db.query<
      OrgPaymentConfig & {
        id: string;
        name: string;
        whatsapp_enabled: number;
        whatsapp_notify_absent: number;
        whatsapp_notify_fee_due: number;
      }
    >(
      `SELECT id, name, upi_id, upi_payee_name, payment_gateway_provider,
              payment_gateway_key, payment_gateway_secret, payment_webhook_secret,
              whatsapp_enabled, whatsapp_notify_absent, whatsapp_notify_fee_due
       FROM organizations
       WHERE status = 'active' AND whatsapp_enabled = 1`,
    );

    let absentAlertsSent = 0;
    let feeRemindersSent = 0;

    for (const org of orgs) {
      if (Number(org.whatsapp_notify_absent) === 1) {
        const holiday = await db.queryOne(
          `SELECT id FROM academic_calendar_events
           WHERE organization_id = $1 AND is_holiday = 1 AND start_date <= $2 AND end_date >= $2 LIMIT 1`,
          [org.id, today],
        );
        if (!holiday) {
          const absentees = await db.query<{
            attendance_id: string;
            student_id: string;
            first_name: string;
            last_name: string;
            admission_no: string;
            phone: string | null;
            guardian_phone: string | null;
          }>(
            `SELECT sa.id AS attendance_id, s.id AS student_id, s.first_name, s.last_name, s.admission_no, s.phone,
                    (SELECT sg.phone FROM student_guardians sg WHERE sg.student_id = s.id ORDER BY sg.is_primary DESC LIMIT 1) AS guardian_phone
             FROM student_attendance sa
             JOIN students s ON s.id = sa.student_id
             WHERE sa.organization_id = $1 AND sa.attendance_date = $2
               AND sa.status = 'absent' AND COALESCE(sa.alert_sent, 0) = 0`,
            [org.id, today],
          );
          for (const ab of absentees) {
            const stuName = `${ab.first_name} ${ab.last_name}`.trim();
            const r = await sendOrgWhatsappMessage({
              organizationId: org.id,
              toPhone: ab.guardian_phone || ab.phone,
              recipientName: stuName,
              recipientType: ab.guardian_phone ? 'guardian' : 'student',
              recipientId: ab.student_id,
              eventType: 'student_absentee_alert',
              messageBody: `Absent Alert (${org.name}): ${stuName} (${ab.admission_no}) was marked ABSENT on ${today}.`,
            });
            if (r.status === 'sent') {
              absentAlertsSent++;
              await db.run('UPDATE student_attendance SET alert_sent = 1 WHERE id = $1', [ab.attendance_id]);
            }
          }
        }
      }

      if (Number(org.whatsapp_notify_fee_due) === 1) {
        const dueInvoices = await db.query<{
          id: string;
          invoice_no: string;
          due_date: string;
          student_id: string;
          balance: number;
          student_name: string;
          student_phone: string | null;
          guardian_phone: string | null;
        }>(
          `SELECT fi.id, fi.invoice_no, fi.due_date, fi.student_id,
                  ROUND((fi.total_amount - fi.discount_amount + fi.fine_amount - fi.paid_amount)::numeric, 2)::double precision AS balance,
                  s.first_name || ' ' || s.last_name AS student_name,
                  s.phone AS student_phone,
                  (SELECT sg.phone FROM student_guardians sg WHERE sg.student_id = s.id ORDER BY sg.is_primary DESC LIMIT 1) AS guardian_phone
           FROM fee_invoices fi
           JOIN students s ON s.id = fi.student_id
           WHERE fi.organization_id = $1
             AND fi.status IN ('unpaid', 'partial', 'overdue')
             AND fi.due_date <= $2
             AND (fi.total_amount - fi.discount_amount + fi.fine_amount - fi.paid_amount) > 0
             AND NOT EXISTS (
               SELECT 1 FROM whatsapp_logs wl
               WHERE wl.organization_id = fi.organization_id
                 AND wl.recipient_id = fi.student_id
                 AND wl.event_type = 'fee_due_reminder'
                 AND substr(wl.created_at, 1, 10) = $3
             )
           LIMIT 200`,
          [org.id, in3Days, today],
        );

        for (const inv of dueInvoices) {
          const payLink = createOrgUpiPaymentLink({
            organization: org,
            invoiceNumber: inv.invoice_no,
            amountDue: inv.balance,
            studentName: inv.student_name,
          });
          const payHint = payLink.upiIntentUrl ? ` Pay via UPI: ${payLink.upiIntentUrl}` : '';
          const r = await sendOrgWhatsappMessage({
            organizationId: org.id,
            toPhone: inv.guardian_phone || inv.student_phone,
            recipientName: inv.student_name,
            recipientType: inv.guardian_phone ? 'guardian' : 'student',
            recipientId: inv.student_id,
            eventType: 'fee_due_reminder',
            messageBody: `Fee Reminder (${org.name}): Invoice ${inv.invoice_no} for ${inv.student_name} has INR ${inv.balance.toFixed(2)} due by ${inv.due_date}.${payHint}`,
          });
          if (r.status === 'sent') feeRemindersSent++;
        }
      }
    }

    res.json({ ok: true, date: today, absentAlertsSent, feeRemindersSent });
  }),
);
