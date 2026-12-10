import { Router } from 'express';
import { isAdminRole, userHasPermission } from '../config/permissions.js';
import { getDb } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';

export const dashboardRouter = Router();
dashboardRouter.use(requireAuth, requireTenant);

dashboardRouter.get(
  '/summary',
  asyncHandler(async (req, res) => {
    const db = getDb();
    const orgId = req.tenantId!;
    const user = req.user!;
    const isAdmin = isAdminRole(user.role);
    const hasAny = (...perms: string[]) => isAdmin || perms.some((p) => userHasPermission(user, p));

    const canStudents = hasAny('students.view', 'students.manage');
    const canAdmissions = hasAny('leads.view', 'leads.manage', 'admissions.view', 'admissions.manage');
    const canEmployees = hasAny('employees.view', 'employees.manage', 'leaves.view', 'leaves.approve');
    const canFees = hasAny('fees.view', 'fees.structures.manage', 'fees.invoices.manage', 'fees.payments.collect');
    const canDocs = hasAny(
      'students.documents.view',
      'students.documents.manage',
      'students.documents.verify',
      'employees.documents.view',
      'employees.documents.manage',
      'employees.documents.verify',
    );
    const canStudentAtt = hasAny('attendance.students.view', 'attendance.students.mark');
    const canEmployeeAtt = hasAny('attendance.employees.view', 'attendance.employees.manage');
    const today = new Date().toISOString().slice(0, 10);

    const activeStudents = canStudents
      ? ((await db.queryOne<{ total: number }>(
          "SELECT COUNT(*)::int AS total FROM students WHERE organization_id = $1 AND status = 'active'",
          [orgId],
        ))?.total ?? 0)
      : null;

    const activeEmployees = canEmployees
      ? ((await db.queryOne<{ total: number }>(
          "SELECT COUNT(*)::int AS total FROM employees WHERE organization_id = $1 AND employment_status IN ('active', 'on_leave')",
          [orgId],
        ))?.total ?? 0)
      : null;

    const feeTotals = canFees
      ? await db.queryOne<{ total_billed: number; total_collected: number; total_pending: number }>(
          `SELECT COALESCE(SUM(total_amount - discount_amount + fine_amount), 0)::double precision AS total_billed,
                  COALESCE(SUM(paid_amount), 0)::double precision AS total_collected,
                  COALESCE(SUM(CASE WHEN status != 'waived' THEN (total_amount - discount_amount + fine_amount - paid_amount) ELSE 0 END), 0)::double precision AS total_pending
           FROM fee_invoices WHERE organization_id = $1`,
          [orgId],
        )
      : null;

    const inquiries = canAdmissions
      ? await db.query<{ stage: string; cnt: number }>(
          `SELECT stage, COUNT(*)::int AS cnt
           FROM admission_inquiries
           WHERE organization_id = $1
           GROUP BY stage`,
          [orgId],
        )
      : [];

    const pendingDocs = canDocs
      ? ((await db.queryOne<{ total: number }>(
          "SELECT COUNT(*)::int AS total FROM documents WHERE organization_id = $1 AND verification_status = 'pending'",
          [orgId],
        ))?.total ?? 0)
      : null;

    const pendingLeaves = canEmployees
      ? ((await db.queryOne<{ total: number }>(
          "SELECT COUNT(*)::int AS total FROM leave_requests WHERE organization_id = $1 AND status = 'pending'",
          [orgId],
        ))?.total ?? 0)
      : null;

    const studentAttToday = canStudentAtt
      ? await db.queryOne<{ marked: number; present: number | null }>(
          `SELECT COUNT(*)::int AS marked,
                  COALESCE(SUM(CASE WHEN status IN ('present', 'late') THEN 1 ELSE 0 END), 0)::int AS present
           FROM student_attendance WHERE organization_id = $1 AND attendance_date = $2`,
          [orgId, today],
        )
      : null;

    const empAttToday = canEmployeeAtt
      ? await db.queryOne<{ marked: number; present: number | null }>(
          `SELECT COUNT(*)::int AS marked,
                  COALESCE(SUM(CASE WHEN status IN ('present', 'late') THEN 1 ELSE 0 END), 0)::int AS present
           FROM employee_attendance WHERE organization_id = $1 AND attendance_date = $2`,
          [orgId, today],
        )
      : null;

    const openInquiries = canAdmissions
      ? inquiries.filter((i) => i.stage !== 'enrolled' && i.stage !== 'lost').reduce((acc, i) => acc + i.cnt, 0)
      : null;

    res.json({
      visibility: {
        students: canStudents,
        admissions: canAdmissions,
        employees: canEmployees,
        fees: canFees,
        documents: canDocs,
        studentAttendance: canStudentAtt,
        employeeAttendance: canEmployeeAtt,
      },
      kpis: {
        activeStudents,
        activeEmployees,
        feeBilled: feeTotals ? feeTotals.total_billed : null,
        feeCollected: feeTotals ? feeTotals.total_collected : null,
        feePending: feeTotals ? feeTotals.total_pending : null,
        openInquiries,
        pendingDocuments: pendingDocs,
        pendingLeaves,
        studentAttendanceToday: studentAttToday
          ? { marked: studentAttToday.marked, present: studentAttToday.present || 0 }
          : null,
        employeeAttendanceToday: empAttToday
          ? { marked: empAttToday.marked, present: empAttToday.present || 0 }
          : null,
      },
      admissionFunnel: inquiries,
    });
  }),
);
