import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { userHasPermission } from '../config/permissions.js';
import { getDb, withTransaction } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requirePermission } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { AppError, ForbiddenError, NotFoundError } from '../utils/errors.js';
import { assertOrgScoped } from '../utils/validation.js';

export const attendanceRouter = Router();
attendanceRouter.use(requireAuth, requireTenant);

function getLocalToday(now = new Date()): string {
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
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

    const items = await getDb().query(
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

    const saved = await withTransaction(async (db) => {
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
          attendance_date, status, remarks, marked_by
        ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
        ON CONFLICT (organization_id, cohort_id, student_id, attendance_date, subject_key)
        DO UPDATE SET
          status = EXCLUDED.status,
          remarks = EXCLUDED.remarks,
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
          rec.remarks || null,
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
    const items = await getDb().query(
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
              e.department, e.designation, e.employee_type,
              ea.id AS attendance_id, ea.status, ea.check_in_time, ea.check_out_time, ea.remarks,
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
  requirePermission('attendance.employees.view', 'attendance.employees.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      employeeId: z.string().optional(),
      action: z.enum(['check_in', 'check_out']),
      date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const now = new Date();
    const localToday = getLocalToday(now);
    const canManage = userHasPermission(req.user!, 'attendance.employees.manage');
    const date = canManage ? (data.date || localToday) : localToday;
    const nowTime = now.toTimeString().slice(0, 5);

    let empId = data.employeeId;
    if (empId) {
      const target = await db.queryOne<{ id: string; user_id: string | null }>(
        'SELECT id, user_id FROM employees WHERE id = $1 AND organization_id = $2',
        [empId, req.tenantId],
      );
      if (!target) throw new NotFoundError('Employee not found in this organization');
      if (!canManage && target.user_id !== req.user!.id) {
        throw new ForbiddenError('You can only check in or out for your own employee record');
      }
    } else {
      const emp = await db.queryOne<{ id: string }>(
        'SELECT id FROM employees WHERE user_id = $1 AND organization_id = $2',
        [req.user!.id, req.tenantId],
      );
      if (!emp) throw new NotFoundError('No linked employee record found for current user');
      empId = emp.id;
    }

    const existingAtt = await db.queryOne<{ status: string; check_in_time: string | null; check_out_time: string | null }>(
      'SELECT status, check_in_time, check_out_time FROM employee_attendance WHERE organization_id = $1 AND employee_id = $2 AND attendance_date = $3',
      [req.tenantId, empId, date],
    );

    if (data.action === 'check_in') {
      if (!canManage && existingAtt && ['on_leave', 'holiday', 'absent'].includes(existingAtt.status)) {
        throw new AppError(
          `Cannot check in over an HR-recorded ${existingAtt.status.replace('_', ' ')} status`,
          400,
          'ATTENDANCE_LOCKED',
        );
      }
      await db.run(
        `INSERT INTO employee_attendance (id, organization_id, employee_id, attendance_date, status, check_in_time, marked_by)
         VALUES ($1, $2, $3, $4, 'present', $5, $6)
         ON CONFLICT (organization_id, employee_id, attendance_date)
         DO UPDATE SET check_in_time = COALESCE(employee_attendance.check_in_time, EXCLUDED.check_in_time), status = 'present'`,
        [uuidv4(), req.tenantId, empId, date, nowTime, req.user!.id],
      );
    } else {
      if (!existingAtt || !existingAtt.check_in_time) {
        throw new AppError('Cannot check out before checking in for this date', 400, 'NOT_CHECKED_IN');
      }
      if (!canManage && existingAtt.check_out_time) {
        throw new AppError('You have already checked out for this date', 400, 'ALREADY_CHECKED_OUT');
      }
      await db.run(
        `UPDATE employee_attendance SET check_out_time = $1
         WHERE organization_id = $2 AND employee_id = $3 AND attendance_date = $4`,
        [nowTime, req.tenantId, empId, date],
      );
    }

    res.json({
      item: await db.queryOne(
        'SELECT * FROM employee_attendance WHERE organization_id = $1 AND employee_id = $2 AND attendance_date = $3',
        [req.tenantId, empId, date],
      ),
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
              COALESCE(adjustment_type, 'regular') AS adjustment_type, adjustment_reason, created_at
       FROM employee_attendance
       WHERE organization_id = ? AND employee_id = ? ${dateFilter}
       ORDER BY attendance_date DESC`,
      params,
    );

    res.json({ employee: emp, items });
  }),
);
