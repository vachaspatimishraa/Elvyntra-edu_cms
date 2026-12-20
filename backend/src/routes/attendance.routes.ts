import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { userHasPermission } from '../config/permissions.js';
import { getDb, withTransaction } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requirePermission, requireRoles } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { AppError, ForbiddenError, NotFoundError } from '../utils/errors.js';
import { evaluateGeofence, type GeofenceBranchConfig } from '../utils/geofence.js';
import {
  evaluateCheckInTime,
  evaluateCheckOutTime,
  resolveAttendanceWindows,
  serializeGeofencePolicy,
  type BranchPolicyConfig,
} from '../utils/attendancePolicy.js';
import {
  allowedCohortIds,
  allowedProgramIds,
  assertProgramAccess,
  assertStudentInScope,
  buildStudentScopeSql,
  getUserTeachingScopes,
} from '../utils/teachingScope.js';
import { assertOrgScoped } from '../utils/validation.js';
import { sendOrgWhatsappMessage } from '../utils/whatsapp.js';

export const attendanceRouter = Router();
attendanceRouter.use(requireAuth, requireTenant);

const DEFAULT_TZ_OFFSET_MINUTES =
  process.env.APP_TZ_OFFSET_MINUTES !== undefined && Number.isFinite(Number(process.env.APP_TZ_OFFSET_MINUTES))
    ? Number(process.env.APP_TZ_OFFSET_MINUTES)
    : 330; // Default IST (+05:30)

function resolveTzOffsetMinutes(raw: unknown): number {
  const parsed = Number(raw);
  if (raw !== undefined && raw !== null && raw !== '' && Number.isFinite(parsed) && parsed >= -720 && parsed <= 840) {
    return Math.round(parsed);
  }
  return DEFAULT_TZ_OFFSET_MINUTES;
}

function getShiftedClock(now = new Date(), tzOffsetMinutes = DEFAULT_TZ_OFFSET_MINUTES): { date: string; time: string } {
  const shifted = new Date(now.getTime() + tzOffsetMinutes * 60_000);
  const yyyy = shifted.getUTCFullYear();
  const mm = String(shifted.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(shifted.getUTCDate()).padStart(2, '0');
  const hh = String(shifted.getUTCHours()).padStart(2, '0');
  const min = String(shifted.getUTCMinutes()).padStart(2, '0');
  return { date: `${yyyy}-${mm}-${dd}`, time: `${hh}:${min}` };
}

function getLocalToday(now = new Date(), tzOffsetMinutes = DEFAULT_TZ_OFFSET_MINUTES): string {
  return getShiftedClock(now, tzOffsetMinutes).date;
}

// Student Attendance
attendanceRouter.get(
  '/students',
  requirePermission('attendance.students.view', 'attendance.students.mark'),
  asyncHandler(async (req, res) => {
    const cohortId = String(req.query.cohortId || '');
    const date = String(req.query.date || getLocalToday());
    const subjectKey = String(req.query.subjectId || '');

    if (!cohortId) {
      res.json({ items: [], date });
      return;
    }

    const db = getDb();
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (scopeCtx.isScoped) {
      const cohort = await db.queryOne<{ program_id: string }>(
        'SELECT program_id FROM academic_cohorts WHERE id = $1 AND organization_id = $2',
        [cohortId, req.tenantId],
      );
      if (cohort) {
        assertProgramAccess(scopeCtx, cohort.program_id, 'attendance', { cohortId });
      }
    }

    const items = await db.query(
      `SELECT s.id AS student_id, s.admission_no, s.roll_no,
              s.first_name || ' ' || s.last_name AS student_name,
              sa.id AS attendance_id, sa.status, sa.remarks
       FROM students s
       LEFT JOIN student_attendance sa
         ON sa.student_id = s.id
        AND sa.organization_id = s.organization_id
        AND sa.cohort_id = s.cohort_id
        AND sa.attendance_date = $1
        AND sa.subject_key = $2
       WHERE s.organization_id = $3 AND s.cohort_id = $4 AND s.status = 'active'
       ORDER BY s.roll_no ASC, s.first_name ASC`,
      [date, subjectKey, req.tenantId, cohortId],
    );

    res.json({ items, date, cohortId, subjectId: subjectKey || null });
  }),
);

attendanceRouter.post(
  '/students/bulk',
  requirePermission('attendance.students.mark'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      cohortId: z.string().min(1),
      date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
      subjectId: z.string().optional().nullable(),
      reason: z.string().max(300).optional(),
      records: z
        .array(
          z.object({
            studentId: z.string().min(1),
            status: z.enum(['present', 'absent', 'late', 'half_day', 'excused']),
            remarks: z.string().optional(),
          }),
        )
        .min(1),
    });
    const data = schema.parse(req.body);
    const todayStr = getLocalToday();
    const isAdjustedDate = data.date !== todayStr;
    const adjType = data.date < todayStr ? 'backdated' : data.date > todayStr ? 'future' : 'regular';
    const trimmedReason = data.reason?.trim() || '';
    if (isAdjustedDate && trimmedReason.length < 3) {
      throw new AppError(
        `A reason (min 3 characters) is required when marking ${adjType} attendance (${data.date}).`,
        400,
        'REASON_REQUIRED',
      );
    }

    const saved = await withTransaction(async (db) => {
      const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
      if (scopeCtx.isScoped) {
        for (const entry of data.records) {
          await assertStudentInScope(db, scopeCtx, req.tenantId!, entry.studentId, 'attendance');
        }
      }
      const cohort = await db.queryOne<{ id: string; session_id: string }>(
        'SELECT id, session_id FROM academic_cohorts WHERE id = $1 AND organization_id = $2',
        [data.cohortId, req.tenantId],
      );
      if (!cohort) throw new NotFoundError('Class/Semester cohort not found');

      await assertOrgScoped(db, 'subjects', data.subjectId, req.tenantId!, 'Subject');

      const subjectKey = data.subjectId || '';
      const upsertSql = `
        INSERT INTO student_attendance (
          id, organization_id, session_id, cohort_id, student_id, subject_id, subject_key,
          attendance_date, status, remarks, adjustment_type, adjustment_reason, marked_by
        ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)
        ON CONFLICT (organization_id, cohort_id, student_id, attendance_date, subject_key)
        DO UPDATE SET
          status = EXCLUDED.status,
          remarks = EXCLUDED.remarks,
          adjustment_type = EXCLUDED.adjustment_type,
          adjustment_reason = EXCLUDED.adjustment_reason,
          marked_by = EXCLUDED.marked_by
      `;

      for (const rec of data.records) {
        await assertOrgScoped(db, 'students', rec.studentId, req.tenantId!, 'Student');
        await db.run(upsertSql, [
          uuidv4(),
          req.tenantId,
          cohort.session_id,
          cohort.id,
          rec.studentId,
          data.subjectId || null,
          subjectKey,
          data.date,
          rec.status,
          rec.remarks || (isAdjustedDate ? trimmedReason : null),
          adjType,
          isAdjustedDate ? trimmedReason : null,
          req.user!.id,
        ]);
      }
      return data.records.length;
    });

    res.status(201).json({ savedCount: saved });
  }),
);

attendanceRouter.get(
  '/students/summary',
  requirePermission('attendance.students.view', 'attendance.students.mark'),
  asyncHandler(async (req, res) => {
    const cohortId = typeof req.query.cohortId === 'string' ? req.query.cohortId : null;
    const params: unknown[] = [req.tenantId];
    let filter = '';
    if (cohortId) {
      filter = ' AND s.cohort_id = ?';
      params.push(cohortId);
    }
    const db = getDb();
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (scopeCtx.isScoped) {
      if (cohortId) {
        const cohort = await db.queryOne<{ program_id: string }>(
          'SELECT program_id FROM academic_cohorts WHERE id = $1 AND organization_id = $2',
          [cohortId, req.tenantId],
        );
        if (cohort) {
          assertProgramAccess(scopeCtx, cohort.program_id, 'attendance', { cohortId });
        }
      }
      const scopeSql = buildStudentScopeSql(scopeCtx, 'attendance', 's');
      filter += scopeSql.sql;
      params.push(...scopeSql.params);
    }
    const items = await db.query(
      `SELECT s.id AS student_id, s.admission_no, s.first_name || ' ' || s.last_name AS student_name,
              COUNT(sa.id)::int AS total_sessions,
              COALESCE(SUM(CASE WHEN sa.status IN ('present', 'late') THEN 1 ELSE 0 END), 0)::int AS present_sessions,
              COALESCE(SUM(CASE WHEN sa.status = 'absent' THEN 1 ELSE 0 END), 0)::int AS absent_sessions,
              CASE WHEN COUNT(sa.id) = 0 THEN 100.0
                   ELSE ROUND((100.0 * SUM(CASE WHEN sa.status IN ('present', 'late') THEN 1 ELSE 0 END) / COUNT(sa.id))::numeric, 1)::double precision
              END AS attendance_percentage
       FROM students s
       LEFT JOIN student_attendance sa ON sa.student_id = s.id AND sa.organization_id = s.organization_id
       WHERE s.organization_id = ? AND s.status = 'active' ${filter}
       GROUP BY s.id
       ORDER BY attendance_percentage ASC`,
      params,
    );
    res.json({ items });
  }),
);

// Employee Attendance
attendanceRouter.get(
  '/employees',
  requirePermission('attendance.employees.view', 'attendance.employees.manage'),
  asyncHandler(async (req, res) => {
    const date = String(req.query.date || getLocalToday());
    const items = await getDb().query(
      `SELECT e.id AS employee_id, e.employee_code, e.first_name || ' ' || e.last_name AS employee_name,
              e.department, e.designation, e.employee_type, e.geofence_exempt,
              ea.id AS attendance_id, ea.status, ea.check_in_time, ea.check_out_time, ea.remarks,
              ea.check_in_lat, ea.check_in_lng, ea.check_in_distance_meters, ea.geofence_status,
              COALESCE(ea.adjustment_type, 'regular') AS adjustment_type, ea.adjustment_reason
       FROM employees e
       LEFT JOIN employee_attendance ea
         ON ea.employee_id = e.id
        AND ea.organization_id = e.organization_id
        AND ea.attendance_date = $1
       WHERE e.organization_id = $2 AND e.employment_status IN ('active', 'on_leave')
       ORDER BY e.department ASC, e.first_name ASC`,
      [date, req.tenantId],
    );

    res.json({ items, date });
  }),
);

attendanceRouter.post(
  '/employees/bulk',
  requirePermission('attendance.employees.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
      adjustmentReason: z.string().optional(),
      records: z
        .array(
          z.object({
            employeeId: z.string().min(1),
            status: z.enum(['present', 'absent', 'late', 'half_day', 'on_leave', 'holiday']),
            checkInTime: z.string().optional(),
            checkOutTime: z.string().optional(),
            remarks: z.string().optional(),
            adjustmentReason: z.string().optional(),
          }),
        )
        .min(1),
    });
    const data = schema.parse(req.body);
    const today = getLocalToday();
    const adjustmentType: 'regular' | 'backdated' | 'advance' =
      data.date < today ? 'backdated' : data.date > today ? 'advance' : 'regular';

    if (adjustmentType !== 'regular') {
      const globalReason = data.adjustmentReason?.trim() || '';
      const missing = data.records.some((r) => !(r.adjustmentReason?.trim() || globalReason));
      if (missing) {
        throw new AppError(
          `A reason is required when marking ${adjustmentType === 'backdated' ? 'previous day (backdated)' : 'future (advance)'} attendance.`,
          400,
          'REASON_REQUIRED',
        );
      }
    }

    const saved = await withTransaction(async (db) => {
      const upsertSql = `
        INSERT INTO employee_attendance (
          id, organization_id, employee_id, attendance_date, status, check_in_time, check_out_time, remarks,
          adjustment_type, adjustment_reason, marked_by
        ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
        ON CONFLICT (organization_id, employee_id, attendance_date)
        DO UPDATE SET
          status = EXCLUDED.status,
          check_in_time = COALESCE(EXCLUDED.check_in_time, employee_attendance.check_in_time),
          check_out_time = COALESCE(EXCLUDED.check_out_time, employee_attendance.check_out_time),
          remarks = EXCLUDED.remarks,
          adjustment_type = EXCLUDED.adjustment_type,
          adjustment_reason = EXCLUDED.adjustment_reason,
          marked_by = EXCLUDED.marked_by
      `;

      for (const r of data.records) {
        await assertOrgScoped(db, 'employees', r.employeeId, req.tenantId!, 'Employee');
        const reason = adjustmentType === 'regular' ? null : (r.adjustmentReason?.trim() || data.adjustmentReason?.trim() || null);
        await db.run(upsertSql, [
          uuidv4(),
          req.tenantId,
          r.employeeId,
          data.date,
          r.status,
          r.checkInTime || null,
          r.checkOutTime || null,
          r.remarks || null,
          adjustmentType,
          reason,
          req.user!.id,
        ]);
      }
      return data.records.length;
    });

    res.status(201).json({ savedCount: saved, adjustmentType });
  }),
);

attendanceRouter.post(
  '/employees/check-in-out',
  requireRoles('super_admin', 'org_admin', 'accountant', 'hr_manager', 'teacher', 'admissions_counselor', 'staff'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      employeeId: z.string().optional(),
      action: z.enum(['check_in', 'check_out']),
      date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
      lat: z.number().min(-90).max(90).optional().nullable(),
      lng: z.number().min(-180).max(180).optional().nullable(),
      isMocked: z.boolean().optional(),
      remarks: z.string().max(300).optional(),
      tzOffsetMinutes: z.number().min(-720).max(840).optional(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const tzOffset = resolveTzOffsetMinutes(data.tzOffsetMinutes);
    const clock = getShiftedClock(new Date(), tzOffset);
    const localToday = clock.date;
    const canManage = userHasPermission(req.user!, 'attendance.employees.manage');
    const date = canManage ? (data.date || localToday) : localToday;
    const nowTime = clock.time;

    let emp: { id: string; user_id: string | null; branch_id: string | null; geofence_exempt: number } | null = null;
    if (data.employeeId) {
      emp =
        (await db.queryOne<{ id: string; user_id: string | null; branch_id: string | null; geofence_exempt: number }>(
          'SELECT id, user_id, branch_id, geofence_exempt FROM employees WHERE id = $1 AND organization_id = $2',
          [data.employeeId, req.tenantId],
        )) ?? null;
      if (!emp) throw new NotFoundError('Employee not found in this organization');
      if (!canManage && emp.user_id !== req.user!.id) {
        throw new ForbiddenError('You can only check in or out for your own employee record');
      }
    } else {
      emp =
        (await db.queryOne<{ id: string; user_id: string | null; branch_id: string | null; geofence_exempt: number }>(
          'SELECT id, user_id, branch_id, geofence_exempt FROM employees WHERE user_id = $1 AND organization_id = $2',
          [req.user!.id, req.tenantId],
        )) ?? null;
      if (!emp) throw new NotFoundError('No linked employee record found for current user');
    }
    const empId = emp.id;

    // Resolve branch geofence (fallback to org's main branch if employee has no branch assigned)
    const branch =
      (emp.branch_id
        ? await db.queryOne<GeofenceBranchConfig & BranchPolicyConfig>(
            `SELECT id, name, latitude, longitude, geofence_radius_meters, geofence_enabled,
                    time_window_enabled, operating_start, operating_end, attendance_policy_mode,
                    check_in_early_minutes, late_grace_minutes, late_cutoff_time,
                    check_in_start, check_in_end, check_out_start, check_out_end,
                    half_day_enabled, half_day_check_in_start, half_day_check_in_end,
                    half_day_check_out_start, half_day_check_out_end
             FROM branches WHERE id = $1 AND organization_id = $2`,
            [emp.branch_id, req.tenantId],
          )
        : await db.queryOne<GeofenceBranchConfig & BranchPolicyConfig>(
            `SELECT id, name, latitude, longitude, geofence_radius_meters, geofence_enabled,
                    time_window_enabled, operating_start, operating_end, attendance_policy_mode,
                    check_in_early_minutes, late_grace_minutes, late_cutoff_time,
                    check_in_start, check_in_end, check_out_start, check_out_end,
                    half_day_enabled, half_day_check_in_start, half_day_check_in_end,
                    half_day_check_out_start, half_day_check_out_end
             FROM branches WHERE organization_id = $1 ORDER BY is_main DESC, created_at ASC LIMIT 1`,
            [req.tenantId],
          )) ?? null;

    const isSelfCheckIn = !data.employeeId || emp.user_id === req.user!.id || !canManage;
    const geo = evaluateGeofence({
      branch,
      employeeExempt: Number(emp.geofence_exempt) === 1 || (canManage && !isSelfCheckIn),
      lat: data.lat ?? null,
      lng: data.lng ?? null,
      isMocked: Boolean(data.isMocked),
    });

    if (!geo.allowed) {
      const code =
        geo.status === 'blocked_mock_gps'
          ? 'MOCK_GPS_DETECTED'
          : geo.status === 'missing_location'
            ? 'LOCATION_REQUIRED'
            : 'GEOFENCE_OUTSIDE_RADIUS';
      throw new AppError(geo.reason || 'Location verification failed for campus attendance', 403, code);
    }

    const existingAtt = await db.queryOne<{ status: string; check_in_time: string | null; check_out_time: string | null }>(
      'SELECT status, check_in_time, check_out_time FROM employee_attendance WHERE organization_id = $1 AND employee_id = $2 AND attendance_date = $3',
      [req.tenantId, empId, date],
    );

    // Enforce organization operating hours (Early -> Present -> Late -> Half Day -> Blocked)
    const windows = resolveAttendanceWindows(branch);
    let resolvedStatus: 'present' | 'late' | 'half_day' = 'present';
    const enforceWindow = isSelfCheckIn && windows.enabled && Number(emp.geofence_exempt) !== 1;
    if (enforceWindow) {
      const check =
        data.action === 'check_in'
          ? evaluateCheckInTime(nowTime, windows)
          : evaluateCheckOutTime(nowTime, existingAtt?.status, windows);
      if (!check.allowed) {
        throw new AppError(check.message, 403, 'OUTSIDE_TIME_WINDOW');
      }
      resolvedStatus = check.status;
    } else if (data.action === 'check_out' && existingAtt?.status) {
      resolvedStatus =
        existingAtt.status === 'half_day' ? 'half_day' : existingAtt.status === 'late' ? 'late' : 'present';
    }

    if (data.action === 'check_in') {
      if (!canManage && existingAtt && ['on_leave', 'holiday', 'absent'].includes(existingAtt.status)) {
        throw new AppError(
          `Cannot check in over an HR-recorded ${existingAtt.status.replace('_', ' ')} status`,
          400,
          'ATTENDANCE_LOCKED',
        );
      }
      await db.run(
        `INSERT INTO employee_attendance (
           id, organization_id, employee_id, attendance_date, status, check_in_time,
           check_in_lat, check_in_lng, check_in_distance_meters, geofence_status, remarks, marked_by
         )
         VALUES ($1, $2, $3, $4, $12, $5, $6, $7, $8, $9, $10, $11)
         ON CONFLICT (organization_id, employee_id, attendance_date)
         DO UPDATE SET
           check_in_time = COALESCE(employee_attendance.check_in_time, EXCLUDED.check_in_time),
           check_in_lat = COALESCE(employee_attendance.check_in_lat, EXCLUDED.check_in_lat),
           check_in_lng = COALESCE(employee_attendance.check_in_lng, EXCLUDED.check_in_lng),
           check_in_distance_meters = COALESCE(employee_attendance.check_in_distance_meters, EXCLUDED.check_in_distance_meters),
           geofence_status = EXCLUDED.geofence_status,
           remarks = COALESCE(EXCLUDED.remarks, employee_attendance.remarks),
           status = CASE WHEN employee_attendance.check_in_time IS NULL THEN EXCLUDED.status ELSE employee_attendance.status END`,
        [
          uuidv4(),
          req.tenantId,
          empId,
          date,
          nowTime,
          data.lat ?? null,
          data.lng ?? null,
          geo.distanceMeters,
          geo.status,
          data.remarks?.trim() || null,
          req.user!.id,
          resolvedStatus,
        ],
      );
    } else {
      if (!existingAtt || !existingAtt.check_in_time) {
        throw new AppError('Cannot check out before checking in for this date', 400, 'NOT_CHECKED_IN');
      }
      if (!canManage && existingAtt.check_out_time) {
        throw new AppError('You have already checked out for this date', 400, 'ALREADY_CHECKED_OUT');
      }
      await db.run(
        `UPDATE employee_attendance SET
           check_out_time = $1,
           check_out_lat = $2,
           check_out_lng = $3,
           check_out_distance_meters = $4,
           geofence_status = CASE WHEN $5 = 'outside' THEN $5 ELSE COALESCE(geofence_status, $5) END,
           status = CASE WHEN $9 = 'half_day' THEN 'half_day' ELSE status END
         WHERE organization_id = $6 AND employee_id = $7 AND attendance_date = $8`,
        [
          nowTime,
          data.lat ?? null,
          data.lng ?? null,
          geo.distanceMeters,
          geo.status,
          req.tenantId,
          empId,
          date,
          resolvedStatus,
        ],
      );
    }

    res.json({
      item: await db.queryOne(
        'SELECT * FROM employee_attendance WHERE organization_id = $1 AND employee_id = $2 AND attendance_date = $3',
        [req.tenantId, empId, date],
      ),
      geofence: geo,
    });
  }),
);

attendanceRouter.get(
  '/employees/summary',
  requirePermission('attendance.employees.view', 'attendance.employees.manage'),
  asyncHandler(async (req, res) => {
    const now = new Date();
    const monthRaw = Number(req.query.month || now.getMonth() + 1);
    const yearRaw = Number(req.query.year || now.getFullYear());
    const month = Number.isInteger(monthRaw) && monthRaw >= 1 && monthRaw <= 12 ? monthRaw : now.getMonth() + 1;
    const year = Number.isInteger(yearRaw) && yearRaw >= 2000 && yearRaw <= 2100 ? yearRaw : now.getFullYear();
    const ymPrefix = `${year}-${String(month).padStart(2, '0')}`;

    const items = await getDb().query(
      `SELECT e.id AS employee_id, e.employee_code,
              e.first_name || ' ' || e.last_name AS employee_name,
              e.department, e.designation, e.employee_type,
              COUNT(ea.id)::int AS total_marked,
              COALESCE(SUM(CASE WHEN ea.status = 'present' THEN 1 ELSE 0 END), 0)::int AS present_days,
              COALESCE(SUM(CASE WHEN ea.status = 'late' THEN 1 ELSE 0 END), 0)::int AS late_days,
              COALESCE(SUM(CASE WHEN ea.status = 'half_day' THEN 1 ELSE 0 END), 0)::int AS half_days,
              COALESCE(SUM(CASE WHEN ea.status = 'absent' THEN 1 ELSE 0 END), 0)::int AS absent_days,
              COALESCE(SUM(CASE WHEN ea.status = 'on_leave' THEN 1 ELSE 0 END), 0)::int AS leave_days,
              COALESCE(SUM(CASE WHEN ea.status = 'holiday' THEN 1 ELSE 0 END), 0)::int AS holiday_days,
              COALESCE(SUM(CASE WHEN ea.adjustment_type = 'backdated' THEN 1 ELSE 0 END), 0)::int AS backdated_days,
              COALESCE(SUM(CASE WHEN ea.adjustment_type = 'advance' THEN 1 ELSE 0 END), 0)::int AS advance_days,
              CASE WHEN COUNT(ea.id) = 0 THEN 0.0
                   ELSE ROUND((100.0 * SUM(CASE WHEN ea.status IN ('present', 'late', 'half_day') THEN 1 ELSE 0 END) / COUNT(ea.id))::numeric, 1)::double precision
              END AS attendance_percentage
       FROM employees e
       LEFT JOIN employee_attendance ea
         ON ea.employee_id = e.id
        AND ea.organization_id = e.organization_id
        AND substr(ea.attendance_date, 1, 7) = $1
       WHERE e.organization_id = $2 AND e.employment_status IN ('active', 'on_leave')
       GROUP BY e.id
       ORDER BY e.department ASC, e.first_name ASC`,
      [ymPrefix, req.tenantId],
    );

    res.json({ items, month, year });
  }),
);

attendanceRouter.get(
  '/employees/:employeeId/history',
  requirePermission('attendance.employees.view', 'attendance.employees.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const emp = await db.queryOne(
      `SELECT id, employee_code, first_name || ' ' || last_name AS employee_name, department, designation, employee_type
       FROM employees WHERE id = $1 AND organization_id = $2`,
      [req.params.employeeId, req.tenantId],
    );
    if (!emp) throw new NotFoundError('Employee not found');

    const month = req.query.month ? Number(req.query.month) : null;
    const year = req.query.year ? Number(req.query.year) : null;
    const params: unknown[] = [req.tenantId, req.params.employeeId];
    let dateFilter = '';
    if (month && year && Number.isInteger(month) && month >= 1 && month <= 12 && Number.isInteger(year)) {
      dateFilter = ' AND substr(attendance_date, 1, 7) = ?';
      params.push(`${year}-${String(month).padStart(2, '0')}`);
    }

    const items = await db.query(
      `SELECT id, attendance_date, status, check_in_time, check_out_time, remarks,
              check_in_lat, check_in_lng, check_in_distance_meters, geofence_status,
              COALESCE(adjustment_type, 'regular') AS adjustment_type, adjustment_reason, created_at
       FROM employee_attendance
       WHERE organization_id = ? AND employee_id = ? ${dateFilter}
       ORDER BY attendance_date DESC`,
      params,
    );

    res.json({ employee: emp, items });
  }),
);

// Self-service Employee Attendance Tracker (monthly log + KPIs + geofence config)
attendanceRouter.get(
  '/employees/my',
  requireRoles('super_admin', 'org_admin', 'accountant', 'hr_manager', 'teacher', 'admissions_counselor', 'staff'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const emp = await db.queryOne<{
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
      [req.user!.id, req.tenantId],
    );
    if (!emp) {
      res.json({ linked: false, employee: null, geofence: null, today: null, summary: null, items: [] });
      return;
    }

    const branch = emp.branch_id
      ? await db.queryOne<GeofenceBranchConfig & BranchPolicyConfig>(
          `SELECT id, name, latitude, longitude, geofence_radius_meters, geofence_enabled,
                  time_window_enabled, operating_start, operating_end, attendance_policy_mode,
                  check_in_early_minutes, late_grace_minutes, late_cutoff_time,
                  check_in_start, check_in_end, check_out_start, check_out_end,
                  half_day_enabled, half_day_check_in_start, half_day_check_in_end,
                  half_day_check_out_start, half_day_check_out_end
           FROM branches WHERE id = $1 AND organization_id = $2`,
          [emp.branch_id, req.tenantId],
        )
      : await db.queryOne<GeofenceBranchConfig & BranchPolicyConfig>(
          `SELECT id, name, latitude, longitude, geofence_radius_meters, geofence_enabled,
                  time_window_enabled, operating_start, operating_end, attendance_policy_mode,
                  check_in_early_minutes, late_grace_minutes, late_cutoff_time,
                  check_in_start, check_in_end, check_out_start, check_out_end,
                  half_day_enabled, half_day_check_in_start, half_day_check_in_end,
                  half_day_check_out_start, half_day_check_out_end
           FROM branches WHERE organization_id = $1 ORDER BY is_main DESC, created_at ASC LIMIT 1`,
          [req.tenantId],
        );

    const tzOffset = resolveTzOffsetMinutes(req.query.tzOffsetMinutes);
    const todayDate = getLocalToday(new Date(), tzOffset);
    const monthParam =
      typeof req.query.month === 'string' && /^\d{4}-\d{2}$/.test(req.query.month)
        ? req.query.month
        : todayDate.slice(0, 7);
    const yearPrefix = todayDate.slice(0, 4);
    const curMonthPrefix = todayDate.slice(0, 7);
    const startDateParam =
      typeof req.query.startDate === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(req.query.startDate)
        ? req.query.startDate
        : null;
    const endDateParam =
      typeof req.query.endDate === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(req.query.endDate)
        ? req.query.endDate
        : null;

    const filterStart = startDateParam || `${monthParam}-01`;
    const filterEnd = endDateParam || `${monthParam}-31`;

    const summarizeRows = (rows: Array<{ attendance_date: string; status: string }>) => {
      let present = 0;
      let late = 0;
      let absent = 0;
      let halfDay = 0;
      let onLeave = 0;
      let holiday = 0;
      const absentDates: string[] = [];
      for (const row of rows) {
        if (row.status === 'present') present++;
        else if (row.status === 'late') late++;
        else if (row.status === 'absent') {
          absent++;
          absentDates.push(row.attendance_date);
        } else if (row.status === 'half_day') halfDay++;
        else if (row.status === 'on_leave') onLeave++;
        else if (row.status === 'holiday') holiday++;
      }
      const workingMarked = present + late + absent + halfDay + onLeave;
      const percentage = workingMarked > 0 ? Math.round(((present + late + halfDay * 0.5) / workingMarked) * 1000) / 10 : 0;
      return { present, late, absent, halfDay, onLeave, holiday, workingMarked, percentage, absentDates: absentDates.sort() };
    };

    const [todayRow, items, currentMonthRows, yearlyRows] = await Promise.all([
      db.queryOne(
        'SELECT * FROM employee_attendance WHERE organization_id = $1 AND employee_id = $2 AND attendance_date = $3',
        [req.tenantId, emp.id, todayDate],
      ),
      db.query<{
        id: string;
        attendance_date: string;
        status: string;
        check_in_time: string | null;
        check_out_time: string | null;
        check_in_distance_meters: number | null;
        geofence_status: string | null;
        remarks: string | null;
      }>(
        `SELECT id, attendance_date, status, check_in_time, check_out_time,
                check_in_distance_meters, geofence_status, remarks,
                COALESCE(adjustment_type, 'regular') AS adjustment_type, adjustment_reason
         FROM employee_attendance
         WHERE organization_id = $1 AND employee_id = $2
           AND attendance_date >= $3 AND attendance_date <= $4
         ORDER BY attendance_date DESC`,
        [req.tenantId, emp.id, filterStart, filterEnd],
      ),
      db.query<{ attendance_date: string; status: string }>(
        `SELECT attendance_date, status FROM employee_attendance
         WHERE organization_id = $1 AND employee_id = $2 AND substr(attendance_date, 1, 7) = $3`,
        [req.tenantId, emp.id, curMonthPrefix],
      ),
      db.query<{ attendance_date: string; status: string }>(
        `SELECT attendance_date, status FROM employee_attendance
         WHERE organization_id = $1 AND employee_id = $2 AND substr(attendance_date, 1, 4) = $3`,
        [req.tenantId, emp.id, yearPrefix],
      ),
    ]);

    const filteredSummary = summarizeRows(items);
    const currentMonthSummary = summarizeRows(currentMonthRows);
    const yearlySummary = summarizeRows(yearlyRows);

    res.json({
      linked: true,
      month: monthParam,
      startDate: filterStart,
      endDate: filterEnd,
      employee: {
        ...emp,
        full_name: `${emp.first_name} ${emp.last_name}`.trim(),
        geofence_exempt: Number(emp.geofence_exempt) === 1,
      },
      geofence: serializeGeofencePolicy(branch),
      today: todayRow ?? null,
      summary: filteredSummary,
      filteredSummary: { startDate: filterStart, endDate: filterEnd, ...filteredSummary },
      currentMonthSummary: { month: curMonthPrefix, ...currentMonthSummary },
      yearlySummary: { year: yearPrefix, ...yearlySummary },
      items,
    });
  }),
);

// Monthly Student Attendance Register Grid (1..28/30/31 with weekday & holiday shading)
attendanceRouter.get(
  '/students/monthly-register',
  requirePermission('attendance.students.view', 'attendance.students.mark'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      month: z.coerce.number().int().min(1).max(12),
      year: z.coerce.number().int().min(2000).max(2100),
      programId: z.string().min(1),
      cohortId: z.string().optional(),
      branchId: z.string().optional(),
    });
    const q = schema.parse(req.query);
    const db = getDb();
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    let effectiveCohortId = q.cohortId || null;
    if (scopeCtx.isScoped && !effectiveCohortId) {
      const scopedCohorts = allowedCohortIds(scopeCtx, q.programId);
      if (scopedCohorts !== null && scopedCohorts.length > 0) {
        effectiveCohortId = scopedCohorts[0];
      }
    }
    assertProgramAccess(scopeCtx, q.programId, 'attendance', { cohortId: effectiveCohortId });
    await assertOrgScoped(db, 'academic_programs', q.programId, req.tenantId!, 'Program');
    if (effectiveCohortId) await assertOrgScoped(db, 'academic_cohorts', effectiveCohortId, req.tenantId!, 'Cohort');
    if (q.branchId) await assertOrgScoped(db, 'branches', q.branchId, req.tenantId!, 'Branch');

    const monthPrefix = `${q.year}-${String(q.month).padStart(2, '0')}`;
    const daysInMonth = new Date(Date.UTC(q.year, q.month, 0)).getUTCDate();
    const monthStart = `${monthPrefix}-01`;
    const monthEnd = `${monthPrefix}-${String(daysInMonth).padStart(2, '0')}`;

    const holidays = await db.query<{ title: string; start_date: string; end_date: string }>(
      `SELECT title, start_date, end_date
       FROM academic_calendar_events
       WHERE organization_id = $1 AND is_holiday = 1
         AND start_date <= $2 AND end_date >= $3`,
      [req.tenantId, monthEnd, monthStart],
    );

    const weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    const days: Array<{
      day: number;
      date: string;
      weekday: string;
      isSunday: boolean;
      isHoliday: boolean;
      holidayTitle: string | null;
    }> = [];
    for (let d = 1; d <= daysInMonth; d++) {
      const dateStr = `${monthPrefix}-${String(d).padStart(2, '0')}`;
      const dow = new Date(Date.UTC(q.year, q.month - 1, d)).getUTCDay();
      const matchedHoliday = holidays.find((h) => h.start_date <= dateStr && h.end_date >= dateStr);
      days.push({
        day: d,
        date: dateStr,
        weekday: weekdays[dow],
        isSunday: dow === 0,
        isHoliday: Boolean(matchedHoliday),
        holidayTitle: matchedHoliday?.title ?? null,
      });
    }

    const whereClauses = ['s.organization_id = $1', 's.program_id = $2', "s.status = 'active'"];
    const params: unknown[] = [req.tenantId, q.programId];
    if (effectiveCohortId) {
      params.push(effectiveCohortId);
      whereClauses.push(`s.cohort_id = $${params.length}`);
    }
    if (q.branchId) {
      params.push(q.branchId);
      whereClauses.push(`s.branch_id = $${params.length}`);
    }

    const students = await db.query<{
      id: string;
      admission_no: string;
      roll_no: string | null;
      first_name: string;
      last_name: string;
      phone: string | null;
    }>(
      `SELECT s.id, s.admission_no, s.roll_no, s.first_name, s.last_name, s.phone
       FROM students s
       WHERE ${whereClauses.join(' AND ')}
       ORDER BY COALESCE(s.roll_no, s.admission_no) ASC, s.first_name ASC`,
      params,
    );

    const attParams: unknown[] = [req.tenantId, q.programId, monthPrefix];
    let attCohortSql = '';
    if (effectiveCohortId) {
      attParams.push(effectiveCohortId);
      attCohortSql = ` AND s.cohort_id = $${attParams.length}`;
    }

    const records = await db.query<{
      student_id: string;
      attendance_date: string;
      status: string;
      remarks: string | null;
      alert_sent: number;
    }>(
      `SELECT sa.student_id, sa.attendance_date, sa.status, sa.remarks, sa.alert_sent
       FROM student_attendance sa
       JOIN students s ON s.id = sa.student_id
       WHERE sa.organization_id = $1
         AND s.program_id = $2
         AND substr(sa.attendance_date, 1, 7) = $3
         AND COALESCE(sa.subject_key, '') = ''${attCohortSql}`,
      attParams,
    );

    const cellMap = new Map<string, Record<string, string>>();
    for (const r of records) {
      const dayNum = String(parseInt(r.attendance_date.slice(8, 10), 10));
      let m = cellMap.get(r.student_id);
      if (!m) {
        m = {};
        cellMap.set(r.student_id, m);
      }
      m[dayNum] = r.status;
    }

    const registerStudents = students.map((s) => {
      const studentDays = cellMap.get(s.id) || {};
      let present = 0;
      let absent = 0;
      let leave = 0;
      let halfDay = 0;
      let late = 0;
      for (const st of Object.values(studentDays)) {
        if (st === 'present') present++;
        else if (st === 'absent') absent++;
        else if (st === 'leave') leave++;
        else if (st === 'half_day') halfDay++;
        else if (st === 'late') late++;
      }
      const marked = present + absent + leave + halfDay + late;
      const percentage = marked > 0 ? Math.round(((present + late + halfDay * 0.5) / marked) * 1000) / 10 : 0;
      return {
        id: s.id,
        admissionNumber: s.admission_no,
        rollNumber: s.roll_no,
        fullName: `${s.first_name} ${s.last_name}`.trim(),
        days: studentDays,
        summary: { present, absent, leave, halfDay, late, marked, percentage },
      };
    });

    const todayStr = getLocalToday();
    const markedDates = new Set<string>();
    let todayPresent = 0;
    let todayAbsent = 0;
    let todayLeave = 0;
    let todayMarked = 0;
    for (const r of records) {
      markedDates.add(r.attendance_date);
      if (r.attendance_date === todayStr) {
        todayMarked++;
        if (r.status === 'present' || r.status === 'late') todayPresent++;
        else if (r.status === 'absent') todayAbsent++;
        else if (r.status === 'leave') todayLeave++;
      }
    }

    const scheduledWorkingDays = days.filter((d) => !d.isSunday && !d.isHoliday).length;
    let totalPresentWeighted = 0;
    let totalMarkedCells = 0;
    for (const rs of registerStudents) {
      totalPresentWeighted += rs.summary.present + rs.summary.late + rs.summary.halfDay * 0.5;
      totalMarkedCells += rs.summary.marked;
    }
    const averageAttendancePercentage =
      totalMarkedCells > 0 ? Math.round((totalPresentWeighted / totalMarkedCells) * 1000) / 10 : 0;

    res.json({
      year: q.year,
      month: q.month,
      monthPrefix,
      daysInMonth,
      today: todayStr,
      days,
      students: registerStudents,
      monthSummary: {
        totalStudents: registerStudents.length,
        workingDaysCount: markedDates.size,
        scheduledWorkingDays,
        todayPresent,
        todayAbsent,
        todayLeave,
        todayMarked,
        averageAttendancePercentage,
      },
    });
  }),
);

// Single-cell interactive update from the Monthly Attendance Grid
attendanceRouter.post(
  '/students/cell',
  requirePermission('attendance.students.mark'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      studentId: z.string().min(1),
      date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
      status: z.enum(['present', 'absent', 'late', 'half_day', 'leave', 'clear']),
      remarks: z.string().max(300).optional(),
      reason: z.string().max(300).optional(),
    });
    const data = schema.parse(req.body);
    const todayStr = getLocalToday();
    const isAdjustedDate = data.date !== todayStr;
    const adjType = data.date < todayStr ? 'backdated' : data.date > todayStr ? 'future' : 'regular';
    const trimmedReason = data.reason?.trim() || data.remarks?.trim() || '';
    if (data.status !== 'clear' && isAdjustedDate && trimmedReason.length < 3) {
      throw new AppError(
        `Confirmation reason (min 3 characters) is required for ${adjType} attendance (${data.date}).`,
        400,
        'REASON_REQUIRED',
      );
    }
    const db = getDb();
    const stu = await db.queryOne<{ id: string; session_id: string | null; program_id: string | null; cohort_id: string | null }>(
      'SELECT id, session_id, program_id, cohort_id FROM students WHERE id = $1 AND organization_id = $2',
      [data.studentId, req.tenantId],
    );
    if (!stu) throw new NotFoundError('Student not found in this organization');
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    assertProgramAccess(scopeCtx, stu.program_id, 'attendance', { cohortId: stu.cohort_id });

    if (data.status === 'clear') {
      await db.run(
        "DELETE FROM student_attendance WHERE organization_id = $1 AND student_id = $2 AND attendance_date = $3 AND COALESCE(subject_key, '') = ''",
        [req.tenantId, data.studentId, data.date],
      );
      res.json({ studentId: data.studentId, date: data.date, status: null });
      return;
    }

    const existingCell = await db.queryOne<{ id: string }>(
      "SELECT id FROM student_attendance WHERE organization_id = $1 AND student_id = $2 AND attendance_date = $3 AND COALESCE(subject_key, '') = '' LIMIT 1",
      [req.tenantId, data.studentId, data.date],
    );

    if (existingCell) {
      await db.run(
        'UPDATE student_attendance SET status = $1, remarks = $2, adjustment_type = $3, adjustment_reason = $4, marked_by = $5 WHERE id = $6',
        [
          data.status,
          data.remarks?.trim() || (isAdjustedDate ? trimmedReason : null),
          adjType,
          isAdjustedDate ? trimmedReason : null,
          req.user!.id,
          existingCell.id,
        ],
      );
    } else {
      await db.run(
        `INSERT INTO student_attendance (
           id, organization_id, session_id, cohort_id, student_id, subject_id, subject_key,
           attendance_date, status, remarks, adjustment_type, adjustment_reason, marked_by
         ) VALUES ($1, $2, $3, $4, $5, NULL, '', $6, $7, $8, $9, $10, $11)`,
        [
          uuidv4(),
          req.tenantId,
          stu.session_id || null,
          stu.cohort_id || null,
          data.studentId,
          data.date,
          data.status,
          data.remarks?.trim() || (isAdjustedDate ? trimmedReason : null),
          adjType,
          isAdjustedDate ? trimmedReason : null,
          req.user!.id,
        ],
      );
    }

    res.json({
      item: await db.queryOne(
        "SELECT * FROM student_attendance WHERE organization_id = $1 AND student_id = $2 AND attendance_date = $3 AND COALESCE(subject_key, '') = '' LIMIT 1",
        [req.tenantId, data.studentId, data.date],
      ),
    });
  }),
);

// Trigger WhatsApp alerts for un-notified absent students on a given date (skips holidays & repeats)
attendanceRouter.post(
  '/students/absentee-alerts',
  requirePermission('attendance.students.mark', 'notices.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
      programId: z.string().optional(),
      cohortId: z.string().optional(),
    });
    const data = schema.parse(req.body || {});
    const targetDate = data.date || getLocalToday();
    const db = getDb();

    const holiday = await db.queryOne<{ id: string; title: string }>(
      `SELECT id, title FROM academic_calendar_events
       WHERE organization_id = $1 AND is_holiday = 1 AND start_date <= $2 AND end_date >= $2 LIMIT 1`,
      [req.tenantId, targetDate],
    );
    if (holiday) {
      res.json({
        date: targetDate,
        skippedHoliday: holiday.title,
        sentCount: 0,
        skippedCount: 0,
        failedCount: 0,
        results: [],
      });
      return;
    }

    const org = await db.queryOne<{ name: string }>('SELECT name FROM organizations WHERE id = $1', [req.tenantId]);
    const filters = ["sa.organization_id = $1", "sa.attendance_date = $2", "sa.status = 'absent'", "COALESCE(sa.alert_sent, 0) = 0"];
    const params: unknown[] = [req.tenantId, targetDate];
    if (data.programId) {
      params.push(data.programId);
      filters.push(`s.program_id = $${params.length}`);
    }
    if (data.cohortId) {
      params.push(data.cohortId);
      filters.push(`s.cohort_id = $${params.length}`);
    }

    const absentees = await db.query<{
      attendance_id: string;
      student_id: string;
      first_name: string;
      last_name: string;
      admission_no: string;
      student_phone: string | null;
      guardian_phone: string | null;
      guardian_name: string | null;
    }>(
      `SELECT sa.id AS attendance_id, s.id AS student_id, s.first_name, s.last_name, s.admission_no,
              s.phone AS student_phone,
              (SELECT sg.phone FROM student_guardians sg WHERE sg.student_id = s.id ORDER BY sg.is_primary DESC LIMIT 1) AS guardian_phone,
              (SELECT sg.full_name FROM student_guardians sg WHERE sg.student_id = s.id ORDER BY sg.is_primary DESC LIMIT 1) AS guardian_name
       FROM student_attendance sa
       JOIN students s ON s.id = sa.student_id
       WHERE ${filters.join(' AND ')}`,
      params,
    );

    let sentCount = 0;
    let skippedCount = 0;
    let failedCount = 0;
    const results = [];

    for (const row of absentees) {
      const phone = row.guardian_phone || row.student_phone;
      const studentFull = `${row.first_name} ${row.last_name}`.trim();
      const msg = `Absent Alert (${org?.name || 'School'}): Dear ${row.guardian_name || 'Parent/Guardian'}, ${studentFull} (${row.admission_no}) was marked ABSENT on ${targetDate}. Please inform the class teacher if on approved leave.`;
      const resItem = await sendOrgWhatsappMessage({
        organizationId: req.tenantId!,
        toPhone: phone,
        recipientName: row.guardian_name || studentFull,
        recipientType: row.guardian_phone ? 'guardian' : 'student',
        recipientId: row.student_id,
        eventType: 'student_absentee_alert',
        messageBody: msg,
        sentBy: req.user!.id,
      });

      if (resItem.status === 'sent') {
        sentCount++;
        await db.run('UPDATE student_attendance SET alert_sent = 1 WHERE id = $1', [row.attendance_id]);
      } else if (resItem.status === 'skipped') {
        skippedCount++;
      } else {
        failedCount++;
      }
      results.push({ studentId: row.student_id, studentName: studentFull, ...resItem });
    }

    res.json({ date: targetDate, sentCount, skippedCount, failedCount, results });
  }),
);
