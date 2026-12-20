import { Router } from 'express';
import { isAdminRole, userHasPermission } from '../config/permissions.js';
import { getDb } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { getUserTeachingScopes } from '../utils/teachingScope.js';
import { serializeGeofencePolicy, type BranchPolicyConfig } from '../utils/attendancePolicy.js';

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

    // Personal Employee Workspace summary (geofence check-in/out + attendance + payslip + calendar)
    const rawTz = Number(req.query.tzOffsetMinutes);
    const defaultTz =
      process.env.APP_TZ_OFFSET_MINUTES !== undefined && Number.isFinite(Number(process.env.APP_TZ_OFFSET_MINUTES))
        ? Number(process.env.APP_TZ_OFFSET_MINUTES)
        : 330; // Default IST (+05:30)
    const tzOffset =
      req.query.tzOffsetMinutes !== undefined && Number.isFinite(rawTz) && rawTz >= -720 && rawTz <= 840
        ? Math.round(rawTz)
        : defaultTz;
    const shifted = new Date(Date.now() + tzOffset * 60_000);
    const todayDate = `${shifted.getUTCFullYear()}-${String(shifted.getUTCMonth() + 1).padStart(2, '0')}-${String(shifted.getUTCDate()).padStart(2, '0')}`;
    const monthPrefix = todayDate.slice(0, 7);
    const yearPrefix = todayDate.slice(0, 4);

    const linkedEmployee = await db.queryOne<{
      id: string;
      employee_code: string;
      first_name: string;
      last_name: string;
      designation: string;
      department: string;
      branch_id: string | null;
      geofence_exempt: number;
    }>(
      `SELECT id, employee_code, first_name, last_name, designation, department, branch_id, geofence_exempt
       FROM employees WHERE user_id = $1 AND organization_id = $2 LIMIT 1`,
      [user.id, orgId],
    );

    let myWorkspace: Record<string, unknown> | null = null;
    if (linkedEmployee) {
      const [branch, todayAtt, monthAttRows, yearAttRows, latestPayslip, upcomingEvents, recentNotices] = await Promise.all([
        linkedEmployee.branch_id
          ? db.queryOne<BranchPolicyConfig & {
              id: string;
              name: string;
              latitude: number | null;
              longitude: number | null;
              geofence_radius_meters: number | null;
              geofence_enabled: number;
            }>(
              `SELECT id, name, latitude, longitude, geofence_radius_meters, geofence_enabled,
                      time_window_enabled, operating_start, operating_end, attendance_policy_mode,
                      check_in_early_minutes, late_grace_minutes, late_cutoff_time,
                      check_in_start, check_in_end, check_out_start, check_out_end,
                      half_day_enabled, half_day_check_in_start, half_day_check_in_end,
                      half_day_check_out_start, half_day_check_out_end
               FROM branches WHERE id = $1 AND organization_id = $2`,
              [linkedEmployee.branch_id, orgId],
            )
          : db.queryOne<BranchPolicyConfig & {
              id: string;
              name: string;
              latitude: number | null;
              longitude: number | null;
              geofence_radius_meters: number | null;
              geofence_enabled: number;
            }>(
              `SELECT id, name, latitude, longitude, geofence_radius_meters, geofence_enabled,
                      time_window_enabled, operating_start, operating_end, attendance_policy_mode,
                      check_in_early_minutes, late_grace_minutes, late_cutoff_time,
                      check_in_start, check_in_end, check_out_start, check_out_end,
                      half_day_enabled, half_day_check_in_start, half_day_check_in_end,
                      half_day_check_out_start, half_day_check_out_end
               FROM branches WHERE organization_id = $1 ORDER BY is_main DESC, created_at ASC LIMIT 1`,
              [orgId],
            ),
        db.queryOne(
          'SELECT * FROM employee_attendance WHERE organization_id = $1 AND employee_id = $2 AND attendance_date = $3',
          [orgId, linkedEmployee.id, todayDate],
        ),
        db.query<{ attendance_date: string; status: string }>(
          `SELECT attendance_date, status FROM employee_attendance
           WHERE organization_id = $1 AND employee_id = $2 AND substr(attendance_date, 1, 7) = $3`,
          [orgId, linkedEmployee.id, monthPrefix],
        ),
        db.query<{ attendance_date: string; status: string }>(
          `SELECT attendance_date, status FROM employee_attendance
           WHERE organization_id = $1 AND employee_id = $2 AND substr(attendance_date, 1, 4) = $3`,
          [orgId, linkedEmployee.id, yearPrefix],
        ),
        db.queryOne(
          `SELECT pi.net_pay, pi.gross_pay, pr.month, pr.year, pr.status AS run_status
           FROM payroll_items pi
           JOIN payroll_runs pr ON pr.id = pi.payroll_run_id
           WHERE pi.employee_id = $1 AND pi.organization_id = $2
           ORDER BY pr.year DESC, pr.month DESC LIMIT 1`,
          [linkedEmployee.id, orgId],
        ),
        db.query(
          `SELECT id, title, event_type, start_date, end_date, is_holiday
           FROM academic_calendar_events
           WHERE organization_id = $1 AND end_date >= $2
           ORDER BY start_date ASC LIMIT 5`,
          [orgId, todayDate],
        ),
        db.query(
          `SELECT id, title, body, audience, created_at
           FROM notices
           WHERE organization_id = $1 AND audience IN ('all', 'employees')
           ORDER BY created_at DESC LIMIT 3`,
          [orgId],
        ),
      ]);

      const summarize = (rows: Array<{ attendance_date: string; status: string }>) => {
        let presentDays = 0;
        let lateDays = 0;
        let absentDays = 0;
        let halfDays = 0;
        let leaveDays = 0;
        const absentDates: string[] = [];
        for (const r of rows) {
          if (r.status === 'present') presentDays++;
          else if (r.status === 'late') lateDays++;
          else if (r.status === 'absent') {
            absentDays++;
            absentDates.push(r.attendance_date);
          } else if (r.status === 'half_day') halfDays++;
          else if (r.status === 'on_leave') leaveDays++;
        }
        const marked = presentDays + lateDays + absentDays + halfDays + leaveDays;
        const percentage = marked > 0 ? Math.round(((presentDays + lateDays + halfDays * 0.5) / marked) * 1000) / 10 : 0;
        return { presentDays, lateDays, absentDays, halfDays, leaveDays, percentage, absentDates: absentDates.sort() };
      };
      const monthStats = summarize(monthAttRows);
      const yearStats = summarize(yearAttRows);

      myWorkspace = {
        employee: {
          id: linkedEmployee.id,
          employeeCode: linkedEmployee.employee_code,
          fullName: `${linkedEmployee.first_name} ${linkedEmployee.last_name}`.trim(),
          designation: linkedEmployee.designation,
          department: linkedEmployee.department,
          branchId: branch?.id ?? linkedEmployee.branch_id,
          branchName: branch?.name ?? null,
          geofenceExempt: Number(linkedEmployee.geofence_exempt) === 1,
        },
        geofence: serializeGeofencePolicy(branch),
        todayAttendance: todayAtt ?? null,
        monthSummary: {
          month: monthPrefix,
          ...monthStats,
        },
        yearlySummary: {
          year: yearPrefix,
          ...yearStats,
        },
        latestPayslip: latestPayslip ?? null,
        upcomingEvents,
        recentNotices,
      };
    }

    const scopeCtx = await getUserTeachingScopes(db, orgId, user.id, user.role);

    const employeeOnlyDashboard = !isAdmin;
    res.json({
      employeeOnlyDashboard,
      visibility: {
        students: !employeeOnlyDashboard && canStudents,
        admissions: !employeeOnlyDashboard && canAdmissions,
        employees: !employeeOnlyDashboard && canEmployees,
        fees: !employeeOnlyDashboard && canFees,
        documents: !employeeOnlyDashboard && canDocs,
        studentAttendance: !employeeOnlyDashboard && canStudentAtt,
        employeeAttendance: !employeeOnlyDashboard && canEmployeeAtt,
      },
      kpis: employeeOnlyDashboard
        ? {
            activeStudents: null,
            activeEmployees: null,
            feeBilled: null,
            feeCollected: null,
            feePending: null,
            openInquiries: null,
            pendingDocuments: null,
            pendingLeaves: null,
            studentAttendanceToday: null,
            employeeAttendanceToday: null,
          }
        : {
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
      admissionFunnel: employeeOnlyDashboard ? [] : inquiries,
      myWorkspace,
      isClassScoped: scopeCtx.isScoped,
      teachingScopes: scopeCtx.scopes,
    });
  }),
);
