import fs from 'node:fs';
import path from 'node:path';
import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { env } from '../config/env.js';
import { getDb } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requirePermission } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { sanitizeSegment, uploadDocumentMiddleware } from '../middleware/upload.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { AppError, ConflictError, NotFoundError } from '../utils/errors.js';
import { buildAcademicCalendarPdf, signPublicDocToken } from '../utils/pdfEngine.js';
import {
  allowedCohortIds,
  allowedProgramIds,
  allowedSubjectIds,
  assertProgramAccess,
  getUserTeachingScopes,
} from '../utils/teachingScope.js';
import { assertOrgScoped, matchesMagicBytes, programDisplaySql, unlinkSafe } from '../utils/validation.js';
import { sendOrgWhatsappMessage } from '../utils/whatsapp.js';

export const academicsRouter = Router();
academicsRouter.use(requireAuth, requireTenant);

const ACADEMICS_READ_PERMS = [
  'academics.view',
  'academics.manage',
  'students.view',
  'students.manage',
  'admissions.view',
  'admissions.manage',
  'leads.view',
  'leads.manage',
  'fees.view',
  'fees.structures.manage',
  'fees.invoices.manage',
  'fees.payments.collect',
];

// Programs (School Classes / College Courses)
academicsRouter.get(
  '/programs',
  requirePermission(...ACADEMICS_READ_PERMS),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    const scopedProgramIds = scopeCtx.isScoped ? allowedProgramIds(scopeCtx) : null;
    if (scopedProgramIds && scopedProgramIds.length === 0) {
      res.json({ items: [] });
      return;
    }
    const params: unknown[] = [req.tenantId];
    let scopeSql = '';
    if (scopedProgramIds) {
      scopeSql = ` AND p.id IN (${scopedProgramIds.map((_, idx) => `$${idx + 2}`).join(', ')})`;
      params.push(...scopedProgramIds);
    }
    const items = await db.query(
      `SELECT p.*, ${programDisplaySql('p')} AS display_name, b.name AS branch_name,
              (SELECT COUNT(*)::int FROM students st WHERE st.program_id = p.id) AS student_count
       FROM academic_programs p
       LEFT JOIN branches b ON b.id = p.branch_id
       WHERE p.organization_id = $1${scopeSql}
       ORDER BY p.sort_order ASC, p.name ASC`,
      params,
    );
    res.json({ items });
  }),
);

academicsRouter.post(
  '/programs',
  requirePermission('academics.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      name: z.string().min(1),
      code: z.string().optional(),
      programKind: z.enum(['school_class', 'college_course']),
      branchId: z.string().optional(),
      durationLabel: z.string().optional(),
      sortOrder: z.number().int().optional(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    await assertOrgScoped(db, 'branches', data.branchId, req.tenantId!, 'Branch');
    const id = uuidv4();
    const cleanCode = data.code?.trim() ? data.code.trim().toUpperCase() : null;
    await db.run(
      `INSERT INTO academic_programs (id, organization_id, branch_id, name, code, program_kind, duration_label, sort_order)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
      [
        id,
        req.tenantId,
        data.branchId || null,
        data.name.trim(),
        cleanCode,
        data.programKind,
        data.durationLabel || null,
        data.sortOrder ?? 0,
      ],
    );
    res.status(201).json({ item: await db.queryOne('SELECT * FROM academic_programs WHERE id = $1', [id]) });
  }),
);

academicsRouter.delete(
  '/programs/:id',
  requirePermission('academics.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne('SELECT id FROM academic_programs WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (!existing) throw new NotFoundError('Program/Class not found');

    const hasCohort = await db.queryOne(
      'SELECT id FROM academic_cohorts WHERE program_id = $1 AND organization_id = $2 LIMIT 1',
      [req.params.id, req.tenantId],
    );
    const hasStudent = await db.queryOne('SELECT id FROM students WHERE program_id = $1 AND organization_id = $2 LIMIT 1', [
      req.params.id,
      req.tenantId,
    ]);
    if (hasCohort || hasStudent) {
      throw new AppError(
        'Cannot delete program while sections/semesters or students are assigned to it',
        409,
        'PROGRAM_IN_USE',
      );
    }

    await db.run('DELETE FROM academic_programs WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    res.json({ deleted: true });
  }),
);

// Cohorts (Sections / Semesters)
academicsRouter.get(
  '/cohorts',
  requirePermission(...ACADEMICS_READ_PERMS),
  asyncHandler(async (req, res) => {
    const programId = typeof req.query.programId === 'string' ? req.query.programId : null;
    const params: unknown[] = [req.tenantId];
    let filter = '';
    if (programId) {
      filter = ' AND c.program_id = ?';
      params.push(programId);
    }
    const db = getDb();
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (scopeCtx.isScoped) {
      const scopedProgramIds = allowedProgramIds(scopeCtx);
      if (scopedProgramIds.length === 0) {
        res.json({ items: [] });
        return;
      }
      filter += ` AND c.program_id IN (${scopedProgramIds.map(() => '?').join(', ')})`;
      params.push(...scopedProgramIds);
      const scopedCohortIds = allowedCohortIds(scopeCtx, programId || null);
      if (scopedCohortIds !== null) {
        if (scopedCohortIds.length === 0) {
          res.json({ items: [] });
          return;
        }
        filter += ` AND c.id IN (${scopedCohortIds.map(() => '?').join(', ')})`;
        params.push(...scopedCohortIds);
      }
    }
    const items = await db.query(
      `SELECT c.*, ${programDisplaySql('p')} AS program_name, p.code AS program_code, s.name AS session_name,
              TRIM(COALESCE(e.first_name, '') || ' ' || COALESCE(e.last_name, '')) AS class_teacher_name,
              (SELECT COUNT(*)::int FROM students st WHERE st.cohort_id = c.id) AS student_count
       FROM academic_cohorts c
       JOIN academic_programs p ON p.id = c.program_id
       JOIN academic_sessions s ON s.id = c.session_id
       LEFT JOIN employees e ON e.id = c.class_teacher_id
       WHERE c.organization_id = ? ${filter}
       ORDER BY p.sort_order ASC, c.name ASC`,
      params,
    );
    res.json({ items });
  }),
);

academicsRouter.post(
  '/cohorts',
  requirePermission('academics.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      programId: z.string().min(1),
      sessionId: z.string().min(1),
      name: z.string().min(1),
      cohortKind: z.enum(['section', 'semester_batch']),
      capacity: z.number().int().positive().optional(),
      classTeacherId: z.string().optional(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    assertProgramAccess(scopeCtx, data.programId, 'academics');
    await assertOrgScoped(db, 'academic_programs', data.programId, req.tenantId!, 'Program');
    await assertOrgScoped(db, 'academic_sessions', data.sessionId, req.tenantId!, 'Academic session');
    await assertOrgScoped(db, 'employees', data.classTeacherId, req.tenantId!, 'Class teacher');
    const id = uuidv4();
    await db.run(
      `INSERT INTO academic_cohorts (id, organization_id, session_id, program_id, name, cohort_kind, capacity, class_teacher_id)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
      [
        id,
        req.tenantId,
        data.sessionId,
        data.programId,
        data.name.trim(),
        data.cohortKind,
        data.capacity ?? 60,
        data.classTeacherId || null,
      ],
    );
    res.status(201).json({ item: await db.queryOne('SELECT * FROM academic_cohorts WHERE id = $1', [id]) });
  }),
);

academicsRouter.delete(
  '/cohorts/:id',
  requirePermission('academics.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne('SELECT id FROM academic_cohorts WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (!existing) throw new NotFoundError('Section/Semester not found');

    const hasStudent = await db.queryOne('SELECT id FROM students WHERE cohort_id = $1 AND organization_id = $2 LIMIT 1', [
      req.params.id,
      req.tenantId,
    ]);
    const hasTimetable = await db.queryOne(
      'SELECT id FROM timetable_slots WHERE cohort_id = $1 AND organization_id = $2 LIMIT 1',
      [req.params.id, req.tenantId],
    );
    if (hasStudent || hasTimetable) {
      throw new AppError(
        'Cannot delete section/semester while students or timetable slots are assigned to it',
        409,
        'COHORT_IN_USE',
      );
    }

    await db.run('DELETE FROM academic_cohorts WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    res.json({ deleted: true });
  }),
);

// Subjects
academicsRouter.get(
  '/subjects',
  requirePermission(...ACADEMICS_READ_PERMS),
  asyncHandler(async (req, res) => {
    const cohortId = typeof req.query.cohortId === 'string' ? req.query.cohortId : null;
    const programId = typeof req.query.programId === 'string' ? req.query.programId : null;
    const academicYear = typeof req.query.academicYear === 'string' ? req.query.academicYear : null;
    const params: unknown[] = [req.tenantId];
    let filter = '';
    if (programId) {
      filter += ' AND s.program_id = ?';
      params.push(programId);
    }
    if (cohortId) {
      filter += ' AND (s.cohort_id = ? OR s.cohort_id IS NULL)';
      params.push(cohortId);
    }
    if (academicYear) {
      filter += ' AND (s.academic_year = ? OR s.academic_year IS NULL)';
      params.push(academicYear);
    }
    const db = getDb();
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (scopeCtx.isScoped) {
      const scopedProgramIds = allowedProgramIds(scopeCtx);
      if (scopedProgramIds.length === 0) {
        res.json({ items: [] });
        return;
      }
      filter += ` AND s.program_id IN (${scopedProgramIds.map(() => '?').join(', ')})`;
      params.push(...scopedProgramIds);
      const scopedSubjectIds = allowedSubjectIds(scopeCtx, programId || null);
      if (scopedSubjectIds !== null) {
        if (scopedSubjectIds.length === 0) {
          res.json({ items: [] });
          return;
        }
        filter += ` AND s.id IN (${scopedSubjectIds.map(() => '?').join(', ')})`;
        params.push(...scopedSubjectIds);
      }
      const scopedCohortIds = allowedCohortIds(scopeCtx, programId || null);
      if (scopedCohortIds !== null) {
        if (scopedCohortIds.length === 0) {
          res.json({ items: [] });
          return;
        }
        filter += ` AND (s.cohort_id IS NULL OR s.cohort_id IN (${scopedCohortIds.map(() => '?').join(', ')}))`;
        params.push(...scopedCohortIds);
      }
    }
    const items = await db.query(
      `SELECT s.*, ${programDisplaySql('p')} AS program_name, c.name AS cohort_name,
              TRIM(COALESCE(e.first_name, '') || ' ' || COALESCE(e.last_name, '')) AS teacher_name
       FROM subjects s
       JOIN academic_programs p ON p.id = s.program_id
       LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
       LEFT JOIN employees e ON e.id = s.teacher_id
       WHERE s.organization_id = ? ${filter}
       ORDER BY s.name ASC`,
      params,
    );
    res.json({ items });
  }),
);

academicsRouter.post(
  '/subjects',
  requirePermission('academics.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      programId: z.string().min(1),
      cohortId: z.string().optional(),
      academicYear: z.string().max(40).optional(),
      name: z.string().min(1),
      code: z.string().min(1),
      credits: z.number().int().positive().optional(),
      subjectType: z.enum(['core', 'elective', 'lab']).optional(),
      teacherId: z.string().optional(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    assertProgramAccess(scopeCtx, data.programId, 'academics', { cohortId: data.cohortId || null });
    await assertOrgScoped(db, 'academic_programs', data.programId, req.tenantId!, 'Program');
    await assertOrgScoped(db, 'academic_cohorts', data.cohortId, req.tenantId!, 'Cohort');
    await assertOrgScoped(db, 'employees', data.teacherId, req.tenantId!, 'Teacher');
    const id = uuidv4();
    await db.run(
      `INSERT INTO subjects (id, organization_id, program_id, cohort_id, academic_year, name, code, credits, subject_type, teacher_id)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
      [
        id,
        req.tenantId,
        data.programId,
        data.cohortId || null,
        data.academicYear?.trim() || null,
        data.name.trim(),
        data.code.trim().toUpperCase(),
        data.credits ?? 1,
        data.subjectType ?? 'core',
        data.teacherId || null,
      ],
    );
    res.status(201).json({ item: await db.queryOne('SELECT * FROM subjects WHERE id = $1', [id]) });
  }),
);

// Timetable Slots with Conflict Detection
academicsRouter.get(
  '/timetable',
  requirePermission('academics.view', 'academics.manage'),
  asyncHandler(async (req, res) => {
    const cohortId = typeof req.query.cohortId === 'string' ? req.query.cohortId : null;
    const params: unknown[] = [req.tenantId];
    let filter = '';
    if (cohortId) {
      filter = ' AND t.cohort_id = ?';
      params.push(cohortId);
    }
    const items = await getDb().query(
      `SELECT t.*, sub.name AS subject_name, sub.code AS subject_code,
              c.name AS cohort_name, ${programDisplaySql('p')} AS program_name,
              TRIM(COALESCE(e.first_name, '') || ' ' || COALESCE(e.last_name, '')) AS teacher_name
       FROM timetable_slots t
       JOIN subjects sub ON sub.id = t.subject_id
       JOIN academic_cohorts c ON c.id = t.cohort_id
       JOIN academic_programs p ON p.id = c.program_id
       LEFT JOIN employees e ON e.id = t.teacher_id
       WHERE t.organization_id = ? ${filter}
       ORDER BY CASE t.day_of_week
         WHEN 'Mon' THEN 1 WHEN 'Tue' THEN 2 WHEN 'Wed' THEN 3
         WHEN 'Thu' THEN 4 WHEN 'Fri' THEN 5 ELSE 6 END,
         t.start_time ASC`,
      params,
    );
    res.json({ items });
  }),
);

academicsRouter.post(
  '/timetable',
  requirePermission('academics.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      sessionId: z.string().min(1),
      cohortId: z.string().min(1),
      subjectId: z.string().min(1),
      teacherId: z.string().optional(),
      dayOfWeek: z.enum(['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']),
      startTime: z.string().regex(/^\d{2}:\d{2}$/),
      endTime: z.string().regex(/^\d{2}:\d{2}$/),
      roomNo: z.string().optional(),
    });
    const data = schema.parse(req.body);
    if (data.endTime <= data.startTime) {
      throw new ConflictError('endTime must be after startTime');
    }

    const db = getDb();
    await assertOrgScoped(db, 'academic_sessions', data.sessionId, req.tenantId!, 'Academic session');
    await assertOrgScoped(db, 'academic_cohorts', data.cohortId, req.tenantId!, 'Cohort');
    const cohortRow = await db.queryOne<{ program_id: string }>(
      'SELECT program_id FROM academic_cohorts WHERE id = $1 AND organization_id = $2',
      [data.cohortId, req.tenantId],
    );
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (cohortRow) {
      assertProgramAccess(scopeCtx, cohortRow.program_id, 'academics', { cohortId: data.cohortId });
    }
    await assertOrgScoped(db, 'subjects', data.subjectId, req.tenantId!, 'Subject');
    await assertOrgScoped(db, 'employees', data.teacherId, req.tenantId!, 'Teacher');
    const conflicts = await db.query<{
      id: string;
      cohort_id: string;
      teacher_id: string | null;
      room_no: string | null;
    }>(
      `SELECT id, cohort_id, teacher_id, room_no
       FROM timetable_slots
       WHERE organization_id = $1
         AND session_id = $2
         AND day_of_week = $3
         AND NOT (end_time <= $4 OR start_time >= $5)`,
      [req.tenantId, data.sessionId, data.dayOfWeek, data.startTime, data.endTime],
    );

    for (const c of conflicts) {
      if (c.cohort_id === data.cohortId) {
        throw new ConflictError('Timetable conflict: this class/semester already has a session at this time');
      }
      if (data.teacherId && c.teacher_id === data.teacherId) {
        throw new ConflictError('Timetable conflict: assigned teacher is already booked at this time');
      }
      if (data.roomNo && c.room_no && c.room_no.toLowerCase() === data.roomNo.trim().toLowerCase()) {
        throw new ConflictError(`Timetable conflict: room ${data.roomNo} is already occupied`);
      }
    }

    const id = uuidv4();
    await db.run(
      `INSERT INTO timetable_slots (id, organization_id, session_id, cohort_id, subject_id, teacher_id, day_of_week, start_time, end_time, room_no)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
      [
        id,
        req.tenantId,
        data.sessionId,
        data.cohortId,
        data.subjectId,
        data.teacherId || null,
        data.dayOfWeek,
        data.startTime,
        data.endTime,
        data.roomNo?.trim() || null,
      ],
    );

    res.status(201).json({ item: await db.queryOne('SELECT * FROM timetable_slots WHERE id = $1', [id]) });
  }),
);

academicsRouter.delete(
  '/timetable/:id',
  requirePermission('academics.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const slot = await db.queryOne<{ id: string; cohort_id: string; program_id: string }>(
      `SELECT t.id, t.cohort_id, c.program_id
       FROM timetable_slots t
       JOIN academic_cohorts c ON c.id = t.cohort_id
       WHERE t.id = $1 AND t.organization_id = $2`,
      [req.params.id, req.tenantId],
    );
    if (!slot) throw new NotFoundError('Timetable slot not found');
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    assertProgramAccess(scopeCtx, slot.program_id, 'academics', { cohortId: slot.cohort_id });
    await db.run('DELETE FROM timetable_slots WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    res.json({ deleted: true });
  }),
);

academicsRouter.delete(
  '/subjects/:id',
  requirePermission('academics.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne<{ id: string; program_id: string; cohort_id: string | null }>(
      'SELECT id, program_id, cohort_id FROM subjects WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Subject not found');
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    assertProgramAccess(scopeCtx, existing.program_id, 'academics', { cohortId: existing.cohort_id });
    await db.run('DELETE FROM subjects WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    res.json({ deleted: true });
  }),
);

// ============================================================================
// Academic Calendar & PDF Engine
// ============================================================================
const CALENDAR_EVENT_TYPES = [
  'holiday',
  'pt1',
  'pt2',
  'pt3',
  'half_term_exam',
  'annual_exam',
  'annual_function',
  'freshers',
  'farewell',
  'sports_day',
  'other',
] as const;

academicsRouter.get(
  '/calendar',
  requirePermission(...ACADEMICS_READ_PERMS, 'calendar.view', 'calendar.manage', 'attendance.students.view'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const sessionId = typeof req.query.sessionId === 'string' ? req.query.sessionId : null;
    const programId = typeof req.query.programId === 'string' ? req.query.programId : null;
    const cohortId = typeof req.query.cohortId === 'string' ? req.query.cohortId : null;
    const eventType = typeof req.query.eventType === 'string' ? req.query.eventType : null;
    const fromDate = typeof req.query.fromDate === 'string' ? req.query.fromDate : null;
    const toDate = typeof req.query.toDate === 'string' ? req.query.toDate : null;

    const clauses = ['e.organization_id = $1'];
    const params: unknown[] = [req.tenantId];
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (scopeCtx.isScoped) {
      const scopedProgramIds = allowedProgramIds(scopeCtx);
      if (scopedProgramIds.length === 0) {
        clauses.push('e.program_id IS NULL');
      } else {
        const startIdx = params.length + 1;
        params.push(...scopedProgramIds);
        clauses.push(
          `(e.program_id IS NULL OR e.program_id IN (${scopedProgramIds.map((_, i) => `$${startIdx + i}`).join(', ')}))`,
        );
      }
    }
    if (programId) {
      params.push(programId);
      clauses.push(`(e.program_id = $${params.length} OR e.program_id IS NULL)`);
    }
    if (cohortId) {
      params.push(cohortId);
      clauses.push(`(e.cohort_id = $${params.length} OR e.cohort_id IS NULL)`);
    }
    if (sessionId) {
      params.push(sessionId);
      clauses.push(`e.session_id = $${params.length}`);
    }
    if (eventType) {
      params.push(eventType);
      clauses.push(`e.event_type = $${params.length}`);
    }
    if (fromDate) {
      params.push(fromDate);
      clauses.push(`e.end_date >= $${params.length}`);
    }
    if (toDate) {
      params.push(toDate);
      clauses.push(`e.start_date <= $${params.length}`);
    }

    const items = await db.query(
      `SELECT e.*, s.name AS session_name, b.name AS branch_name, ${programDisplaySql('p')} AS program_name,
              c.name AS cohort_name
       FROM academic_calendar_events e
       LEFT JOIN academic_sessions s ON s.id = e.session_id
       LEFT JOIN branches b ON b.id = e.branch_id
       LEFT JOIN academic_programs p ON p.id = e.program_id
       LEFT JOIN academic_cohorts c ON c.id = e.cohort_id
       WHERE ${clauses.join(' AND ')}
       ORDER BY e.start_date ASC, e.title ASC`,
      params,
    );
    res.json({ items });
  }),
);

academicsRouter.post(
  '/calendar',
  requirePermission('calendar.manage', 'academics.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      sessionId: z.string().optional().nullable(),
      branchId: z.string().optional().nullable(),
      programId: z.string().optional().nullable(),
      cohortId: z.string().optional().nullable(),
      title: z.string().min(2).max(160),
      eventType: z.enum(CALENDAR_EVENT_TYPES),
      startDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
      endDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
      isHoliday: z.boolean().optional(),
      description: z.string().max(1000).optional().nullable(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (scopeCtx.isScoped) {
      assertProgramAccess(scopeCtx, data.programId, 'calendar', { cohortId: data.cohortId || null });
    }
    await assertOrgScoped(db, 'academic_sessions', data.sessionId ?? undefined, req.tenantId!, 'Session');
    await assertOrgScoped(db, 'branches', data.branchId ?? undefined, req.tenantId!, 'Branch');
    await assertOrgScoped(db, 'academic_programs', data.programId ?? undefined, req.tenantId!, 'Program');
    await assertOrgScoped(db, 'academic_cohorts', data.cohortId ?? undefined, req.tenantId!, 'Section / Cohort');

    const endDate = data.endDate || data.startDate;
    if (endDate < data.startDate) {
      throw new AppError('End date cannot be earlier than start date', 400, 'INVALID_DATE_RANGE');
    }
    const isHoliday = data.isHoliday ?? data.eventType === 'holiday';
    const id = uuidv4();

    await db.run(
      `INSERT INTO academic_calendar_events (
         id, organization_id, branch_id, session_id, program_id, cohort_id, title, event_type,
         start_date, end_date, is_holiday, description, created_by
       ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)`,
      [
        id,
        req.tenantId,
        data.branchId || null,
        data.sessionId || null,
        data.programId || null,
        data.cohortId || null,
        data.title.trim(),
        data.eventType,
        data.startDate,
        endDate,
        isHoliday ? 1 : 0,
        data.description?.trim() || null,
        req.user!.id,
      ],
    );

    res.status(201).json({
      item: await db.queryOne('SELECT * FROM academic_calendar_events WHERE id = $1', [id]),
    });
  }),
);

academicsRouter.patch(
  '/calendar/:id',
  requirePermission('calendar.manage', 'academics.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      title: z.string().min(2).max(160).optional(),
      eventType: z.enum(CALENDAR_EVENT_TYPES).optional(),
      startDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
      endDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
      isHoliday: z.boolean().optional(),
      description: z.string().max(1000).optional().nullable(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const existing = await db.queryOne<{ start_date: string; end_date: string; description: string | null; program_id: string | null }>(
      'SELECT start_date, end_date, description, program_id FROM academic_calendar_events WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Calendar event not found');
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (scopeCtx.isScoped) {
      assertProgramAccess(scopeCtx, existing.program_id, 'calendar');
    }

    const startDate = data.startDate ?? existing.start_date;
    const endDate = data.endDate ?? existing.end_date;
    if (endDate < startDate) {
      throw new AppError('End date cannot be earlier than start date', 400, 'INVALID_DATE_RANGE');
    }

    await db.run(
      `UPDATE academic_calendar_events SET
         title = COALESCE($1, title),
         event_type = COALESCE($2, event_type),
         start_date = $3,
         end_date = $4,
         is_holiday = COALESCE($5, is_holiday),
         description = $6,
         updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
       WHERE id = $7 AND organization_id = $8`,
      [
        data.title?.trim() ?? null,
        data.eventType ?? null,
        startDate,
        endDate,
        data.isHoliday === undefined ? null : data.isHoliday ? 1 : 0,
        data.description === undefined ? existing.description : data.description?.trim() || null,
        req.params.id,
        req.tenantId,
      ],
    );
    res.json({ item: await db.queryOne('SELECT * FROM academic_calendar_events WHERE id = $1', [req.params.id]) });
  }),
);

academicsRouter.delete(
  '/calendar/:id',
  requirePermission('calendar.manage', 'academics.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne<{ id: string; program_id: string | null }>(
      'SELECT id, program_id FROM academic_calendar_events WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Calendar event not found');
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (scopeCtx.isScoped) {
      assertProgramAccess(scopeCtx, existing.program_id, 'calendar');
    }
    await db.run('DELETE FROM academic_calendar_events WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    res.json({ deleted: true });
  }),
);

academicsRouter.get(
  '/calendar/pdf',
  requirePermission(...ACADEMICS_READ_PERMS, 'calendar.view', 'calendar.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const sessionId = typeof req.query.sessionId === 'string' ? req.query.sessionId : null;
    if (req.query.mode === 'link') {
      const token = signPublicDocToken({ kind: 'calendar', organizationId: req.tenantId!, sessionId });
      res.json({ token, publicPath: `/api/v1/public/calendar-pdf/${token}` });
      return;
    }

    const [org, session, events] = await Promise.all([
      db.queryOne<{ name: string; receipt_footer: string | null }>(
        'SELECT name, receipt_footer FROM organizations WHERE id = $1',
        [req.tenantId],
      ),
      sessionId
        ? db.queryOne<{ name: string }>('SELECT name FROM academic_sessions WHERE id = $1 AND organization_id = $2', [
            sessionId,
            req.tenantId,
          ])
        : db.queryOne<{ name: string }>(
            'SELECT name FROM academic_sessions WHERE organization_id = $1 AND is_active = 1 LIMIT 1',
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
        sessionId
          ? `SELECT title, event_type, start_date, end_date, is_holiday, description
             FROM academic_calendar_events WHERE organization_id = $1 AND (session_id = $2 OR session_id IS NULL)
             ORDER BY start_date ASC`
          : `SELECT title, event_type, start_date, end_date, is_holiday, description
             FROM academic_calendar_events WHERE organization_id = $1
             ORDER BY start_date ASC`,
        sessionId ? [req.tenantId, sessionId] : [req.tenantId],
      ),
    ]);

    const buffer = await buildAcademicCalendarPdf({
      organizationName: org?.name || 'Institution',
      sessionName: session?.name ?? null,
      footerText: org?.receipt_footer ?? null,
      events,
    });
    res.setHeader('Content-Type', 'application/pdf');
    res.setHeader('Content-Disposition', 'inline; filename="academic-calendar.pdf"');
    res.send(buffer);
  }),
);

// ============================================================================
// Homework, Classwork, Study Notes & Assignments Hub
// ============================================================================
academicsRouter.get(
  '/classwork',
  requirePermission(...ACADEMICS_READ_PERMS, 'classwork.view', 'classwork.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const programId = typeof req.query.programId === 'string' ? req.query.programId : null;
    const cohortId = typeof req.query.cohortId === 'string' ? req.query.cohortId : null;
    const subjectId = typeof req.query.subjectId === 'string' ? req.query.subjectId : null;
    const resourceType = typeof req.query.resourceType === 'string' ? req.query.resourceType : null;

    const clauses = ['cr.organization_id = $1'];
    const params: unknown[] = [req.tenantId];
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (scopeCtx.isScoped) {
      if (programId) {
        assertProgramAccess(scopeCtx, programId, 'notes', { cohortId, subjectId });
      }
      const scopedProgramIds = allowedProgramIds(scopeCtx);
      if (scopedProgramIds.length === 0) {
        res.json({ items: [] });
        return;
      }
      const startIdx = params.length + 1;
      params.push(...scopedProgramIds);
      clauses.push(`cr.program_id IN (${scopedProgramIds.map((_, i) => `$${startIdx + i}`).join(', ')})`);
    }
    if (programId) {
      params.push(programId);
      clauses.push(`cr.program_id = $${params.length}`);
    }
    if (cohortId) {
      params.push(cohortId);
      clauses.push(`(cr.cohort_id = $${params.length} OR cr.cohort_id IS NULL)`);
    }
    if (subjectId) {
      params.push(subjectId);
      clauses.push(`cr.subject_id = $${params.length}`);
    }
    if (resourceType) {
      params.push(resourceType);
      clauses.push(`cr.resource_type = $${params.length}`);
    }

    const items = await db.query(
      `SELECT cr.*,
              ${programDisplaySql('p')} AS program_name,
              c.name AS cohort_name,
              sub.name AS subject_name,
              u.full_name AS posted_by_name,
              (SELECT COUNT(*)::int FROM student_resource_completions src WHERE src.resource_id = cr.id) AS completion_count
       FROM class_resources cr
       LEFT JOIN academic_programs p ON p.id = cr.program_id
       LEFT JOIN academic_cohorts c ON c.id = cr.cohort_id
       LEFT JOIN subjects sub ON sub.id = cr.subject_id
       LEFT JOIN users u ON u.id = cr.posted_by
       WHERE ${clauses.join(' AND ')}
       ORDER BY cr.created_at DESC
       LIMIT 200`,
      params,
    );
    res.json({ items });
  }),
);

academicsRouter.post(
  '/classwork',
  requirePermission('classwork.manage', 'academics.manage'),
  uploadDocumentMiddleware.single('file'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      programId: z.string().min(1),
      cohortId: z.string().optional().nullable(),
      subjectId: z.string().optional().nullable(),
      sessionId: z.string().optional().nullable(),
      branchId: z.string().optional().nullable(),
      resourceType: z.enum(['homework', 'classwork', 'notes', 'assignment', 'material', 'result']).default('homework'),
      title: z.string().min(2).max(200),
      description: z.string().max(4000).optional().nullable(),
      dueDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional().nullable().or(z.literal('')),
      attachmentUrl: z.string().max(1000).optional().nullable(),
      notifyWhatsapp: z.union([z.boolean(), z.literal('true'), z.literal('false')]).optional(),
    });
    const parsed = schema.parse(req.body);
    const db = getDb();

    try {
      const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
      assertProgramAccess(scopeCtx, parsed.programId, 'notes', {
        cohortId: parsed.cohortId ?? null,
        subjectId: parsed.subjectId ?? null,
      });
      await assertOrgScoped(db, 'academic_programs', parsed.programId, req.tenantId!, 'Program');
      await assertOrgScoped(db, 'academic_cohorts', parsed.cohortId ?? undefined, req.tenantId!, 'Cohort');
      await assertOrgScoped(db, 'subjects', parsed.subjectId ?? undefined, req.tenantId!, 'Subject');

      const id = uuidv4();
      let storedAttachmentUrl = parsed.attachmentUrl?.trim() || null;
      let storedAttachmentName: string | null = null;
      let storedMime: string | null = null;

      if (req.file) {
        const ext = path.extname(req.file.originalname).toLowerCase();
        if (!matchesMagicBytes(req.file.path, ext)) {
          unlinkSafe(req.file.path);
          throw new AppError('Uploaded file signature does not match extension', 400, 'INVALID_FILE_SIGNATURE');
        }
        const targetDir = path.join(env.uploadDir, sanitizeSegment(req.tenantId!), 'classwork');
        fs.mkdirSync(targetDir, { recursive: true });
        const finalPath = path.join(targetDir, `${id}${ext}`);
        fs.renameSync(req.file.path, finalPath);
        storedAttachmentUrl = `/api/v1/academics/classwork/${id}/file`;
        storedAttachmentName = req.file.originalname;
        storedMime = req.file.mimetype;
      }

      await db.run(
        `INSERT INTO class_resources (
           id, organization_id, branch_id, session_id, program_id, cohort_id, subject_id,
           resource_type, title, description, due_date, attachment_url, attachment_name, mime_type, posted_by
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15)`,
        [
          id,
          req.tenantId,
          parsed.branchId || null,
          parsed.sessionId || null,
          parsed.programId,
          parsed.cohortId || null,
          parsed.subjectId || null,
          parsed.resourceType,
          parsed.title.trim(),
          parsed.description?.trim() || null,
          parsed.dueDate || null,
          storedAttachmentUrl,
          storedAttachmentName,
          storedMime,
          req.user!.id,
        ],
      );

      let whatsappSent = 0;
      const shouldNotify = parsed.notifyWhatsapp === true || parsed.notifyWhatsapp === 'true';
      if (shouldNotify) {
        const students = await db.query<{
          id: string;
          first_name: string;
          last_name: string;
          phone: string | null;
          guardian_phone: string | null;
        }>(
          parsed.cohortId
            ? `SELECT s.id, s.first_name, s.last_name, s.phone,
                      (SELECT sg.phone FROM student_guardians sg WHERE sg.student_id = s.id ORDER BY sg.is_primary DESC LIMIT 1) AS guardian_phone
               FROM students s WHERE s.organization_id = $1 AND s.program_id = $2 AND s.cohort_id = $3 AND s.status = 'active' LIMIT 200`
            : `SELECT s.id, s.first_name, s.last_name, s.phone,
                      (SELECT sg.phone FROM student_guardians sg WHERE sg.student_id = s.id ORDER BY sg.is_primary DESC LIMIT 1) AS guardian_phone
               FROM students s WHERE s.organization_id = $1 AND s.program_id = $2 AND s.status = 'active' LIMIT 200`,
          parsed.cohortId ? [req.tenantId, parsed.programId, parsed.cohortId] : [req.tenantId, parsed.programId],
        );
        for (const st of students) {
          const phone = st.guardian_phone || st.phone;
          if (!phone) continue;
          const delivery = await sendOrgWhatsappMessage({
            organizationId: req.tenantId!,
            toPhone: phone,
            recipientName: `${st.first_name} ${st.last_name}`.trim(),
            recipientType: 'student',
            recipientId: st.id,
            eventType: 'classwork_posted',
            messageBody: `New ${parsed.resourceType.toUpperCase()}: ${parsed.title.trim()}${parsed.dueDate ? ` (Due: ${parsed.dueDate})` : ''}. Check your Student App for details.`,
            sentBy: req.user!.id,
          });
          if (delivery.status === 'sent') whatsappSent++;
        }
      }

      const item = await db.queryOne('SELECT * FROM class_resources WHERE id = $1', [id]);
      res.status(201).json({ item, whatsappSent });
    } catch (err) {
      if (req.file?.path) unlinkSafe(req.file.path);
      throw err;
    }
  }),
);

academicsRouter.get(
  '/classwork/:id/file',
  asyncHandler(async (req, res) => {
    const db = getDb();
    const row = await db.queryOne<{
      id: string;
      organization_id: string;
      program_id: string;
      attachment_name: string | null;
      mime_type: string | null;
    }>(
      'SELECT id, organization_id, program_id, attachment_name, mime_type FROM class_resources WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!row) throw new NotFoundError('Resource not found');

    if (req.user!.role === 'student') {
      const stu = await db.queryOne<{ program_id: string | null }>(
        'SELECT program_id FROM students WHERE user_id = $1 AND organization_id = $2 LIMIT 1',
        [req.user!.id, req.tenantId],
      );
      if (!stu || stu.program_id !== row.program_id) {
        throw new NotFoundError('Resource not found');
      }
    }

    const dir = path.join(env.uploadDir, sanitizeSegment(req.tenantId!), 'classwork');
    if (!fs.existsSync(dir)) throw new NotFoundError('Attachment file missing');
    const files = fs.readdirSync(dir);
    const match = files.find((f) => f.startsWith(`${row.id}.`) || f === row.id);
    if (!match) throw new NotFoundError('Attachment file missing');

    if (row.mime_type) res.setHeader('Content-Type', row.mime_type);
    res.setHeader(
      'Content-Disposition',
      `inline; filename="${(row.attachment_name || match).replace(/"/g, '')}"`,
    );
    res.sendFile(path.join(dir, match));
  }),
);

academicsRouter.delete(
  '/classwork/:id',
  requirePermission('classwork.manage', 'academics.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne<{
      id: string;
      program_id: string | null;
      cohort_id: string | null;
      subject_id: string | null;
    }>(
      'SELECT id, program_id, cohort_id, subject_id FROM class_resources WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Resource not found');
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    assertProgramAccess(scopeCtx, existing.program_id, 'notes', {
      cohortId: existing.cohort_id,
      subjectId: existing.subject_id,
    });
    const info = await db.run('DELETE FROM class_resources WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (info.rowCount === 0) throw new NotFoundError('Resource not found');
    res.json({ deleted: true });
  }),
);
