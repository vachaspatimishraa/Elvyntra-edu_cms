import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { getDb, withTransaction } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requirePermission } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { formatDualBranding, type OrganizationRow } from '../utils/branding.js';
import { AppError, ConflictError, ForbiddenError, NotFoundError } from '../utils/errors.js';
import { buildPaginatedResponse, parsePagination } from '../utils/pagination.js';
import { allowedCohortIds, allowedProgramIds, assertProgramAccess, getUserTeachingScopes } from '../utils/teachingScope.js';
import { assertOrgScoped, nextSequenceNo, programDisplaySql } from '../utils/validation.js';

export const examsRouter = Router();
examsRouter.use(requireAuth, requireTenant);

const EXAM_READ_PERMS = ['exams.view', 'exams.manage', 'admit_cards.manage', 'academics.view', 'academics.manage'];

const EXAM_TYPES = [
  'half_yearly',
  'annual',
  'unit_test',
  'pre_board',
  'ct_1',
  'ct_2',
  'sessional_1',
  'sessional_2',
  'mid_sem',
  'final_exam',
  'practical',
  'other',
] as const;

const createExamSchema = z.object({
  sessionId: z.string().min(1),
  programId: z.string().min(1),
  cohortId: z.string().optional().nullable(),
  academicYear: z.string().max(40).optional().nullable(),
  name: z.string().min(2).max(160),
  examType: z.enum(EXAM_TYPES),
  startDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional().nullable(),
  endDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional().nullable(),
  examCenter: z.string().max(160).optional().nullable(),
  instructions: z.string().max(2000).optional().nullable(),
  status: z.enum(['draft', 'scheduled', 'completed']).optional(),
});

// List Exams (Class / Year / Cohort Wise)
examsRouter.get(
  '/',
  requirePermission(...EXAM_READ_PERMS),
  asyncHandler(async (req, res) => {
    const programId = typeof req.query.programId === 'string' ? req.query.programId.trim() : '';
    const cohortId = typeof req.query.cohortId === 'string' ? req.query.cohortId.trim() : '';
    const sessionId = typeof req.query.sessionId === 'string' ? req.query.sessionId.trim() : '';
    const examType = typeof req.query.examType === 'string' ? req.query.examType.trim() : '';
    const academicYear = typeof req.query.academicYear === 'string' ? req.query.academicYear.trim() : '';

    const params: unknown[] = [req.tenantId];
    let sql = `
      SELECT e.*,
             ${programDisplaySql('p')} AS program_name, p.code AS program_code, p.program_kind,
             c.name AS cohort_name,
             s.name AS session_name,
             (SELECT COUNT(*)::int FROM exam_timetable_slots ets WHERE ets.exam_id = e.id) AS slot_count,
             (SELECT COUNT(*)::int FROM admit_cards ac WHERE ac.exam_id = e.id AND ac.status = 'issued') AS admit_card_count
      FROM exams e
      JOIN academic_programs p ON p.id = e.program_id
      JOIN academic_sessions s ON s.id = e.session_id
      LEFT JOIN academic_cohorts c ON c.id = e.cohort_id
      WHERE e.organization_id = ?
    `;

    if (programId) {
      sql += ' AND e.program_id = ?';
      params.push(programId);
    }
    if (cohortId) {
      sql += ' AND e.cohort_id = ?';
      params.push(cohortId);
    }
    if (sessionId) {
      sql += ' AND e.session_id = ?';
      params.push(sessionId);
    }
    if (examType) {
      sql += ' AND e.exam_type = ?';
      params.push(examType);
    }
    if (academicYear) {
      sql += ' AND e.academic_year = ?';
      params.push(academicYear);
    }
    const db = getDb();
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    if (scopeCtx.isScoped) {
      const scopedProgramIds = allowedProgramIds(scopeCtx, 'exams');
      if (scopedProgramIds.length === 0) {
        res.json({ items: [] });
        return;
      }
      sql += ` AND e.program_id IN (${scopedProgramIds.map(() => '?').join(', ')})`;
      params.push(...scopedProgramIds);
      const scopedCohortIds = allowedCohortIds(scopeCtx, programId || null);
      if (scopedCohortIds !== null) {
        if (scopedCohortIds.length === 0) {
          res.json({ items: [] });
          return;
        }
        sql += ` AND (e.cohort_id IS NULL OR e.cohort_id IN (${scopedCohortIds.map(() => '?').join(', ')}))`;
        params.push(...scopedCohortIds);
      }
    }
    sql += ' ORDER BY COALESCE(e.start_date, e.created_at) DESC, e.created_at DESC';

    res.json({ items: await db.query(sql, params) });
  }),
);

// Create Exam
examsRouter.post(
  '/',
  requirePermission('exams.manage'),
  asyncHandler(async (req, res) => {
    const data = createExamSchema.parse(req.body);
    if (data.startDate && data.endDate && data.endDate < data.startDate) {
      throw new AppError('endDate cannot be before startDate', 400, 'INVALID_DATE_RANGE');
    }

    const db = getDb();
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    assertProgramAccess(scopeCtx, data.programId, 'exams', { cohortId: data.cohortId || null });
    await assertOrgScoped(db, 'academic_sessions', data.sessionId, req.tenantId!, 'Academic session');
    await assertOrgScoped(db, 'academic_programs', data.programId, req.tenantId!, 'Program/Class');
    await assertOrgScoped(db, 'academic_cohorts', data.cohortId || undefined, req.tenantId!, 'Section/Semester');

    const id = uuidv4();
    await db.run(
      `INSERT INTO exams (
         id, organization_id, session_id, program_id, cohort_id, academic_year,
         name, exam_type, start_date, end_date, exam_center, instructions, status, created_by
       ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)`,
      [
        id,
        req.tenantId,
        data.sessionId,
        data.programId,
        data.cohortId || null,
        data.academicYear?.trim() || null,
        data.name.trim(),
        data.examType,
        data.startDate || null,
        data.endDate || null,
        data.examCenter?.trim() || null,
        data.instructions?.trim() || null,
        data.status || 'scheduled',
        req.user!.id,
      ],
    );

    const created = await db.queryOne(
      `SELECT e.*, ${programDisplaySql('p')} AS program_name, p.code AS program_code, c.name AS cohort_name, s.name AS session_name
       FROM exams e
       JOIN academic_programs p ON p.id = e.program_id
       JOIN academic_sessions s ON s.id = e.session_id
       LEFT JOIN academic_cohorts c ON c.id = e.cohort_id
       WHERE e.id = $1`,
      [id],
    );
    res.status(201).json({ item: created });
  }),
);

// Update Exam
examsRouter.patch(
  '/:id',
  requirePermission('exams.manage'),
  asyncHandler(async (req, res) => {
    const data = createExamSchema.partial().parse(req.body);
    const db = getDb();
    const existing = await db.queryOne<{ program_id: string; cohort_id: string | null } & Record<string, unknown>>(
      'SELECT * FROM exams WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Exam not found');
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    assertProgramAccess(scopeCtx, existing.program_id, 'exams', { cohortId: existing.cohort_id });
    if (data.programId) {
      assertProgramAccess(scopeCtx, data.programId, 'exams', { cohortId: data.cohortId ?? existing.cohort_id });
    }

    await assertOrgScoped(db, 'academic_sessions', data.sessionId, req.tenantId!, 'Academic session');
    await assertOrgScoped(db, 'academic_programs', data.programId, req.tenantId!, 'Program/Class');
    if (data.cohortId) {
      await assertOrgScoped(db, 'academic_cohorts', data.cohortId, req.tenantId!, 'Section/Semester');
    }

    const nextStart = data.startDate === undefined ? (existing.start_date as string | null) : data.startDate;
    const nextEnd = data.endDate === undefined ? (existing.end_date as string | null) : data.endDate;
    if (nextStart && nextEnd && nextEnd < nextStart) {
      throw new AppError('endDate cannot be before startDate', 400, 'INVALID_DATE_RANGE');
    }

    const nextNullable = (val: string | null | undefined, col: string) =>
      val === undefined ? ((existing[col] as string | null) ?? null) : val?.trim() || null;

    await db.run(
      `UPDATE exams SET
         session_id = COALESCE($1, session_id),
         program_id = COALESCE($2, program_id),
         cohort_id = $3,
         academic_year = $4,
         name = COALESCE($5, name),
         exam_type = COALESCE($6, exam_type),
         start_date = $7,
         end_date = $8,
         exam_center = $9,
         instructions = $10,
         status = COALESCE($11, status)
       WHERE id = $12 AND organization_id = $13`,
      [
        data.sessionId ?? null,
        data.programId ?? null,
        data.cohortId === undefined ? ((existing.cohort_id as string | null) ?? null) : data.cohortId || null,
        nextNullable(data.academicYear, 'academic_year'),
        data.name?.trim() || null,
        data.examType ?? null,
        nextStart ?? null,
        nextEnd ?? null,
        nextNullable(data.examCenter, 'exam_center'),
        nextNullable(data.instructions, 'instructions'),
        data.status ?? null,
        req.params.id,
        req.tenantId,
      ],
    );

    res.json({ item: await db.queryOne('SELECT * FROM exams WHERE id = $1', [req.params.id]) });
  }),
);

// Delete Exam
examsRouter.delete(
  '/:id',
  requirePermission('exams.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne<{ id: string; program_id: string; cohort_id: string | null }>(
      'SELECT id, program_id, cohort_id FROM exams WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Exam not found');
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    assertProgramAccess(scopeCtx, existing.program_id, 'exams', { cohortId: existing.cohort_id });
    await db.run('DELETE FROM exams WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    res.json({ deleted: true });
  }),
);

// Exam Timetable Slots (Subject + Date + Time Wise)
examsRouter.get(
  '/:id/timetable',
  requirePermission(...EXAM_READ_PERMS),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const exam = await db.queryOne('SELECT id FROM exams WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (!exam) throw new NotFoundError('Exam not found');

    const items = await db.query(
      `SELECT ets.*, sub.name AS subject_name, sub.code AS subject_code, sub.subject_type
       FROM exam_timetable_slots ets
       JOIN subjects sub ON sub.id = ets.subject_id
       WHERE ets.exam_id = $1 AND ets.organization_id = $2
       ORDER BY ets.exam_date ASC, ets.start_time ASC`,
      [req.params.id, req.tenantId],
    );
    res.json({ items });
  }),
);

examsRouter.post(
  '/:id/timetable',
  requirePermission('exams.manage'),
  asyncHandler(async (req, res) => {
    const schema = z
      .object({
        subjectId: z.string().min(1).optional(),
        subjectName: z.string().min(1).max(120).optional(),
        subjectCode: z.string().min(1).max(40).optional(),
        subjectType: z.enum(['core', 'elective', 'lab']).optional(),
        examDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
        startTime: z.string().regex(/^\d{2}:\d{2}$/),
        endTime: z.string().regex(/^\d{2}:\d{2}$/),
        roomNo: z.string().max(80).optional(),
        maxMarks: z.number().positive().max(10000).optional(),
        notes: z.string().max(400).optional(),
      })
      .refine((d) => Boolean(d.subjectId || d.subjectName?.trim()), {
        message: 'Either subjectId or subjectName is required',
      });
    const data = schema.parse(req.body);
    if (data.endTime <= data.startTime) {
      throw new AppError('endTime must be after startTime', 400, 'INVALID_TIME_RANGE');
    }

    const db = getDb();
    const exam = await db.queryOne<{
      id: string;
      program_id: string;
      cohort_id: string | null;
      academic_year: string | null;
    }>('SELECT id, program_id, cohort_id, academic_year FROM exams WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (!exam) throw new NotFoundError('Exam not found');

    let subject: { id: string; program_id: string; name: string } | undefined;
    if (data.subjectId) {
      subject = await db.queryOne<{ id: string; program_id: string; name: string }>(
        'SELECT id, program_id, name FROM subjects WHERE id = $1 AND organization_id = $2',
        [data.subjectId, req.tenantId],
      );
      if (!subject) throw new NotFoundError('Subject not found in this organization');
      if (subject.program_id !== exam.program_id) {
        throw new AppError('Selected subject belongs to a different Class/Course than this exam', 400, 'SUBJECT_PROGRAM_MISMATCH');
      }
    } else {
      const subName = data.subjectName!.trim();
      const rawCode = (data.subjectCode?.trim() || subName.replace(/[^A-Za-z0-9]/g, '').slice(0, 6) || 'SUB').toUpperCase();
      subject = await db.queryOne<{ id: string; program_id: string; name: string }>(
        `SELECT id, program_id, name FROM subjects
         WHERE organization_id = $1 AND program_id = $2 AND (LOWER(name) = LOWER($3) OR UPPER(code) = UPPER($4))
         LIMIT 1`,
        [req.tenantId, exam.program_id, subName, rawCode],
      );

      if (!subject) {
        let codeCandidate = rawCode;
        let suffix = 1;
        while (
          await db.queryOne('SELECT 1 AS found FROM subjects WHERE organization_id = $1 AND code = $2', [
            req.tenantId,
            codeCandidate,
          ])
        ) {
          suffix += 1;
          codeCandidate = `${rawCode}${suffix}`;
        }
        const newSubId = uuidv4();
        await db.run(
          `INSERT INTO subjects (id, organization_id, program_id, cohort_id, academic_year, name, code, credits, subject_type)
           VALUES ($1, $2, $3, $4, $5, $6, $7, 1, $8)`,
          [
            newSubId,
            req.tenantId,
            exam.program_id,
            exam.cohort_id,
            exam.academic_year,
            subName,
            codeCandidate,
            data.subjectType ?? 'core',
          ],
        );
        subject = { id: newSubId, program_id: exam.program_id, name: subName };
      }
    }

    const dupSubject = await db.queryOne('SELECT id FROM exam_timetable_slots WHERE exam_id = $1 AND subject_id = $2', [
      exam.id,
      subject.id,
    ]);
    if (dupSubject) {
      throw new ConflictError(`${subject.name} is already scheduled in this exam`);
    }

    const overlap = await db.queryOne(
      `SELECT id FROM exam_timetable_slots
       WHERE exam_id = $1 AND exam_date = $2
         AND NOT (end_time <= $3 OR start_time >= $4)`,
      [exam.id, data.examDate, data.startTime, data.endTime],
    );
    if (overlap) {
      throw new ConflictError('Overlapping exam slot on the same date and time for this exam');
    }

    const slotId = uuidv4();
    await db.run(
      `INSERT INTO exam_timetable_slots (
         id, organization_id, exam_id, subject_id, exam_date, start_time, end_time, room_no, max_marks, notes
       ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
      [
        slotId,
        req.tenantId,
        exam.id,
        subject.id,
        data.examDate,
        data.startTime,
        data.endTime,
        data.roomNo?.trim() || null,
        data.maxMarks ?? 100,
        data.notes?.trim() || null,
      ],
    );

    const created = await db.queryOne(
      `SELECT ets.*, sub.name AS subject_name, sub.code AS subject_code, sub.subject_type
       FROM exam_timetable_slots ets
       JOIN subjects sub ON sub.id = ets.subject_id
       WHERE ets.id = $1`,
      [slotId],
    );
    res.status(201).json({ item: created });
  }),
);

examsRouter.delete(
  '/timetable/:slotId',
  requirePermission('exams.manage'),
  asyncHandler(async (req, res) => {
    const info = await getDb().run('DELETE FROM exam_timetable_slots WHERE id = $1 AND organization_id = $2', [
      req.params.slotId,
      req.tenantId,
    ]);
    if (info.rowCount === 0) throw new NotFoundError('Exam timetable slot not found');
    res.json({ deleted: true });
  }),
);

// Admit Cards
examsRouter.get(
  '/admit-cards',
  requirePermission(...EXAM_READ_PERMS),
  asyncHandler(async (req, res) => {
    const paging = parsePagination(req.query as Record<string, unknown>, 100, 500);
    const examId = typeof req.query.examId === 'string' ? req.query.examId.trim() : '';
    const programId = typeof req.query.programId === 'string' ? req.query.programId.trim() : '';
    const cohortId = typeof req.query.cohortId === 'string' ? req.query.cohortId.trim() : '';
    const search = typeof req.query.search === 'string' ? req.query.search.trim().toLowerCase() : '';

    const whereParts: string[] = ['ac.organization_id = ?'];
    const params: unknown[] = [req.tenantId];

    if (examId) {
      whereParts.push('ac.exam_id = ?');
      params.push(examId);
    }
    if (programId) {
      whereParts.push('e.program_id = ?');
      params.push(programId);
    }
    if (cohortId) {
      whereParts.push('s.cohort_id = ?');
      params.push(cohortId);
    }
    if (search) {
      whereParts.push(
        `(LOWER(s.first_name || ' ' || s.last_name) LIKE ? OR LOWER(s.admission_no) LIKE ? OR LOWER(COALESCE(s.roll_no, '')) LIKE ? OR LOWER(ac.admit_card_no) LIKE ?)`,
      );
      const q = `%${search}%`;
      params.push(q, q, q, q);
    }

    const whereSql = whereParts.join(' AND ');
    const db = getDb();
    const total =
      (
        await db.queryOne<{ cnt: number }>(
          `SELECT COUNT(*)::int AS cnt
           FROM admit_cards ac
           JOIN exams e ON e.id = ac.exam_id
           JOIN students s ON s.id = ac.student_id
           WHERE ${whereSql}`,
          params,
        )
      )?.cnt ?? 0;

    const items = await db.query(
      `SELECT ac.*,
              e.name AS exam_name, e.exam_type, e.start_date, e.end_date, e.exam_center, e.academic_year AS exam_academic_year,
              s.first_name || ' ' || s.last_name AS student_name,
              s.admission_no, s.roll_no, s.academic_year, s.semester,
              ${programDisplaySql('p')} AS program_name, c.name AS cohort_name,
              (SELECT COUNT(*)::int FROM exam_timetable_slots ets WHERE ets.exam_id = e.id) AS slot_count
       FROM admit_cards ac
       JOIN exams e ON e.id = ac.exam_id
       JOIN students s ON s.id = ac.student_id
       LEFT JOIN academic_programs p ON p.id = s.program_id
       LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
       WHERE ${whereSql}
       ORDER BY ac.issued_at DESC, s.first_name ASC
       LIMIT ? OFFSET ?`,
      [...params, paging.limit, paging.offset],
    );

    res.json(buildPaginatedResponse(items, total, paging));
  }),
);

examsRouter.post(
  '/:id/admit-cards/generate',
  requirePermission('admit_cards.manage', 'exams.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      studentId: z.string().min(1).optional(),
      cohortId: z.string().min(1).optional(),
      academicYear: z.string().max(40).optional(),
      roomNo: z.string().max(80).optional(),
      seatPrefix: z.string().max(20).optional(),
    });
    const data = schema.parse(req.body || {});

    const result = await withTransaction(async (db) => {
      const exam = await db.queryOne<{
        id: string;
        program_id: string;
        cohort_id: string | null;
        academic_year: string | null;
      }>('SELECT * FROM exams WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
      if (!exam) throw new NotFoundError('Exam not found');
      const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
      assertProgramAccess(scopeCtx, exam.program_id, 'exams', { cohortId: exam.cohort_id });

      await assertOrgScoped(db, 'students', data.studentId, req.tenantId!, 'Student');
      await assertOrgScoped(db, 'academic_cohorts', data.cohortId, req.tenantId!, 'Section/Semester');

      let targetStudents: Array<{ id: string; roll_no: string | null }> = [];
      if (data.studentId) {
        const stu = await db.queryOne<{ id: string; roll_no: string | null; program_id: string | null }>(
          "SELECT id, roll_no, program_id FROM students WHERE id = $1 AND organization_id = $2 AND status = 'active'",
          [data.studentId, req.tenantId],
        );
        if (!stu) throw new NotFoundError('Active student not found in this organization');
        targetStudents = [{ id: stu.id, roll_no: stu.roll_no }];
      } else {
        const where: string[] = ["organization_id = ? AND status = 'active' AND program_id = ?"];
        const params: unknown[] = [req.tenantId, exam.program_id];
        const effectiveCohort = data.cohortId || exam.cohort_id;
        if (effectiveCohort) {
          where.push('cohort_id = ?');
          params.push(effectiveCohort);
        } else if (scopeCtx.isScoped) {
          const scopedCohortIds = allowedCohortIds(scopeCtx, exam.program_id);
          if (scopedCohortIds !== null) {
            if (scopedCohortIds.length === 0) {
              where.push('1 = 0');
            } else {
              where.push(`cohort_id IN (${scopedCohortIds.map(() => '?').join(', ')})`);
              params.push(...scopedCohortIds);
            }
          }
        }
        const effectiveYear = data.academicYear?.trim();
        if (effectiveYear) {
          where.push('academic_year = ?');
          params.push(effectiveYear);
        }
        targetStudents = await db.query<{ id: string; roll_no: string | null }>(
          `SELECT id, roll_no FROM students WHERE ${where.join(' AND ')} ORDER BY COALESCE(roll_no, admission_no) ASC`,
          params,
        );
      }

      if (targetStudents.length === 0) {
        throw new AppError('No active students matched for admit card generation', 400, 'NO_ELIGIBLE_STUDENTS');
      }

      const existingIds = new Set(
        (
          await db.query<{ student_id: string }>(
            'SELECT student_id FROM admit_cards WHERE exam_id = $1 AND organization_id = $2',
            [exam.id, req.tenantId],
          )
        ).map((r) => r.student_id),
      );

      let generatedCount = 0;
      let skippedCount = 0;
      const createdIds: string[] = [];

      const insSql = `
        INSERT INTO admit_cards (id, organization_id, exam_id, student_id, admit_card_no, seat_no, room_no, status, issued_by)
        VALUES ($1, $2, $3, $4, $5, $6, $7, 'issued', $8)
      `;

      for (let i = 0; i < targetStudents.length; i++) {
        const stu = targetStudents[i];
        if (existingIds.has(stu.id)) {
          skippedCount += 1;
          continue;
        }
        const cardId = uuidv4();
        const cardNo = await nextSequenceNo(db, 'admit_cards', 'admit_card_no', req.tenantId!, 'AC');
        const seatNo = data.seatPrefix
          ? `${data.seatPrefix.trim()}-${String(i + 1).padStart(3, '0')}`
          : stu.roll_no || null;

        await db.run(insSql, [
          cardId,
          req.tenantId,
          exam.id,
          stu.id,
          cardNo,
          seatNo,
          data.roomNo?.trim() || null,
          req.user!.id,
        ]);
        generatedCount += 1;
        createdIds.push(cardId);
      }

      return { generatedCount, skippedCount, createdIds };
    });

    res.status(201).json(result);
  }),
);

examsRouter.get(
  '/admit-cards/:cardId',
  requirePermission(...EXAM_READ_PERMS),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const card = await db.queryOne<{ exam_id: string } & Record<string, unknown>>(
      `SELECT ac.*,
              s.first_name || ' ' || s.last_name AS student_name,
              s.admission_no, s.roll_no, s.dob, s.gender, s.phone AS student_phone, s.email AS student_email,
              s.academic_year, s.semester,
              ${programDisplaySql('p')} AS program_name, p.code AS program_code, p.program_kind,
              c.name AS cohort_name,
              e.name AS exam_name, e.exam_type, e.start_date, e.end_date,
              e.exam_center, e.instructions, e.academic_year AS exam_academic_year,
              ses.name AS session_name
       FROM admit_cards ac
       JOIN exams e ON e.id = ac.exam_id
       JOIN academic_sessions ses ON ses.id = e.session_id
       JOIN students s ON s.id = ac.student_id
       LEFT JOIN academic_programs p ON p.id = s.program_id
       LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
       WHERE ac.id = $1 AND ac.organization_id = $2`,
      [req.params.cardId, req.tenantId],
    );

    if (!card) throw new NotFoundError('Admit card not found');

    const timetable = await db.query(
      `SELECT ets.*, sub.name AS subject_name, sub.code AS subject_code, sub.subject_type
       FROM exam_timetable_slots ets
       JOIN subjects sub ON sub.id = ets.subject_id
       WHERE ets.exam_id = $1 AND ets.organization_id = $2
       ORDER BY ets.exam_date ASC, ets.start_time ASC`,
      [card.exam_id, req.tenantId],
    );

    const org = (await db.queryOne<OrganizationRow>('SELECT * FROM organizations WHERE id = $1', [req.tenantId]))!;

    res.json({
      admitCard: card,
      timetable,
      branding: formatDualBranding(org),
    });
  }),
);

examsRouter.patch(
  '/admit-cards/:cardId',
  requirePermission('admit_cards.manage', 'exams.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      status: z.enum(['issued', 'revoked']).optional(),
      seatNo: z.string().max(40).optional().nullable(),
      roomNo: z.string().max(80).optional().nullable(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const existing = await db.queryOne<{ seat_no: string | null; room_no: string | null }>(
      'SELECT * FROM admit_cards WHERE id = $1 AND organization_id = $2',
      [req.params.cardId, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Admit card not found');

    await db.run(
      `UPDATE admit_cards SET
         status = COALESCE($1, status),
         seat_no = $2,
         room_no = $3
       WHERE id = $4 AND organization_id = $5`,
      [
        data.status ?? null,
        data.seatNo === undefined ? existing.seat_no : data.seatNo?.trim() || null,
        data.roomNo === undefined ? existing.room_no : data.roomNo?.trim() || null,
        req.params.cardId,
        req.tenantId,
      ],
    );

    res.json({ item: await db.queryOne('SELECT * FROM admit_cards WHERE id = $1', [req.params.cardId]) });
  }),
);

examsRouter.delete(
  '/admit-cards/:cardId',
  requirePermission('admit_cards.manage', 'exams.manage'),
  asyncHandler(async (req, res) => {
    const info = await getDb().run('DELETE FROM admit_cards WHERE id = $1 AND organization_id = $2', [
      req.params.cardId,
      req.tenantId,
    ]);
    if (info.rowCount === 0) throw new NotFoundError('Admit card not found');
    res.json({ deleted: true });
  }),
);

// Exam Marks Entry & Bulk CSV Import
examsRouter.get(
  '/:id/marks',
  requirePermission(...EXAM_READ_PERMS),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const examRow = await db.queryOne('SELECT id FROM exams WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (!examRow) throw new NotFoundError('Exam not found');
    const subjectId = typeof req.query.subjectId === 'string' && req.query.subjectId.trim() ? req.query.subjectId.trim() : null;
    const cohortId = typeof req.query.cohortId === 'string' && req.query.cohortId.trim() ? req.query.cohortId.trim() : null;
    const params: unknown[] = [req.tenantId, req.params.id];
    let extraWhere = '';
    if (subjectId) {
      params.push(subjectId);
      extraWhere += ` AND em.subject_id = $${params.length}`;
    }
    if (cohortId) {
      params.push(cohortId);
      extraWhere += ` AND s.cohort_id = $${params.length}`;
    }
    const items = await db.query(
      `SELECT em.*, s.first_name, s.last_name, s.admission_no, s.roll_no, s.cohort_id,
              c.name AS cohort_name, sub.name AS subject_name, sub.code AS subject_code
       FROM exam_marks em
       JOIN students s ON s.id = em.student_id
       LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
       JOIN subjects sub ON sub.id = em.subject_id
       WHERE em.organization_id = $1 AND em.exam_id = $2${extraWhere}
       ORDER BY COALESCE(s.roll_no, s.admission_no) ASC, sub.name ASC`,
      params,
    );
    res.json({ items });
  }),
);

examsRouter.post(
  '/:id/marks',
  requirePermission('exams.manage', 'academics.manage', 'classwork.manage', 'exams.view'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      status: z.enum(['draft', 'published']).default('published'),
      entries: z
        .array(
          z.object({
            studentId: z.string().min(1),
            subjectId: z.string().min(1),
            marksObtained: z.number().min(0).max(10000).nullable().optional(),
            maxMarks: z.number().positive().max(10000).default(100),
            passingMarks: z.number().min(0).max(10000).default(33),
            isAbsent: z.boolean().default(false),
            grade: z.string().max(16).optional().nullable(),
            remarks: z.string().max(300).optional().nullable(),
            status: z.enum(['draft', 'published']).optional(),
          }),
        )
        .min(1)
        .max(1000),
    });
    const { entries, status: batchStatus } = schema.parse(req.body);
    const computeGrade = (obtained: number, maxMarks: number, isAbsent: boolean) => {
      if (isAbsent) return 'AB';
      const pct = maxMarks > 0 ? (obtained / maxMarks) * 100 : 0;
      if (pct >= 90) return 'A+';
      if (pct >= 80) return 'A';
      if (pct >= 70) return 'B+';
      if (pct >= 60) return 'B';
      if (pct >= 50) return 'C';
      if (pct >= 33) return 'D';
      return 'F';
    };
    const saved = await withTransaction(async (db) => {
      const examRow = await db.queryOne<{ id: string; program_id: string; cohort_id: string | null }>(
        'SELECT id, program_id, cohort_id FROM exams WHERE id = $1 AND organization_id = $2',
        [req.params.id, req.tenantId],
      );
      if (!examRow) throw new NotFoundError('Exam not found');
      const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
      const isPrivileged = req.user!.role === 'super_admin' || req.user!.role === 'org_admin';
      if (!isPrivileged && !scopeCtx.isScoped && !req.user!.permissions?.includes('exams.manage') && !req.user!.permissions?.includes('academics.manage')) {
        throw new ForbiddenError('You do not have permission to post exam results');
      }
      for (const e of entries) {
        if (!e.isAbsent && e.marksObtained != null && e.marksObtained > e.maxMarks) {
          throw new AppError(`Marks obtained (${e.marksObtained}) cannot exceed max marks (${e.maxMarks})`, 400, 'INVALID_MARKS');
        }
        await assertOrgScoped(db, 'students', e.studentId, req.tenantId!, 'Student');
        await assertOrgScoped(db, 'subjects', e.subjectId, req.tenantId!, 'Subject');
        assertProgramAccess(scopeCtx, examRow.program_id, 'exams', {
          cohortId: examRow.cohort_id,
          subjectId: e.subjectId,
        });
        const entryStatus = e.status ?? batchStatus;
        const obt = e.isAbsent ? null : (e.marksObtained ?? 0);
        const gradeVal = e.grade?.trim() || computeGrade(obt ?? 0, e.maxMarks, e.isAbsent);
        await db.run(
          `INSERT INTO exam_marks (
             id, organization_id, exam_id, subject_id, student_id, marks_obtained,
             max_marks, passing_marks, is_absent, grade, remarks, status, entered_by
           ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)
           ON CONFLICT (organization_id, exam_id, subject_id, student_id)
           DO UPDATE SET
             marks_obtained = EXCLUDED.marks_obtained,
             max_marks = EXCLUDED.max_marks,
             passing_marks = EXCLUDED.passing_marks,
             is_absent = EXCLUDED.is_absent,
             grade = EXCLUDED.grade,
             remarks = EXCLUDED.remarks,
             status = EXCLUDED.status,
             entered_by = EXCLUDED.entered_by,
             updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')`,
          [
            uuidv4(),
            req.tenantId,
            req.params.id,
            e.subjectId,
            e.studentId,
            obt,
            e.maxMarks,
            e.passingMarks,
            e.isAbsent ? 1 : 0,
            gradeVal,
            e.remarks?.trim() || null,
            entryStatus,
            req.user!.id,
          ],
        );
      }
      return entries.length;
    });
    res.status(201).json({ savedCount: saved, status: batchStatus });
  }),
);

examsRouter.post(
  '/:id/marks/import-csv',
  requirePermission('exams.manage', 'academics.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      csvText: z.string().min(5).max(500000),
      defaultMaxMarks: z.number().positive().max(10000).default(100),
      defaultPassingMarks: z.number().min(0).max(10000).default(33),
    });
    const data = schema.parse(req.body);
    const lines = data.csvText
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter(Boolean);
    if (lines.length < 2) {
      throw new AppError('CSV must contain a header row and at least one data row', 400, 'EMPTY_CSV');
    }

    const headers = lines[0].split(',').map((h) => h.trim().toLowerCase());
    const admIdx = headers.findIndex((h) => ['admission_no', 'admissionno', 'roll_no', 'rollno'].includes(h));
    const subIdx = headers.findIndex((h) => ['subject_code', 'subject_name', 'subject'].includes(h));
    const marksIdx = headers.findIndex((h) => ['marks', 'marks_obtained', 'score'].includes(h));
    const absentIdx = headers.findIndex((h) => ['is_absent', 'absent'].includes(h));
    if (admIdx === -1 || subIdx === -1 || marksIdx === -1) {
      throw new AppError(
        'CSV headers must include admission_no (or roll_no), subject (or subject_code), and marks',
        400,
        'INVALID_CSV_HEADERS',
      );
    }

    const db = getDb();
    const examRow = await db.queryOne('SELECT id FROM exams WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (!examRow) throw new NotFoundError('Exam not found');
    let importedCount = 0;
    const errors: string[] = [];

    for (let i = 1; i < lines.length; i++) {
      const cols = lines[i].split(',').map((c) => c.trim());
      const stuKey = cols[admIdx];
      const subKey = cols[subIdx];
      const rawMarks = cols[marksIdx];
      if (!stuKey || !subKey) {
        errors.push(`Row ${i + 1}: missing student or subject`);
        continue;
      }
      const stu = await db.queryOne<{ id: string }>(
        'SELECT id FROM students WHERE organization_id = $1 AND (LOWER(admission_no) = LOWER($2) OR LOWER(roll_no) = LOWER($2)) LIMIT 1',
        [req.tenantId, stuKey],
      );
      const sub = await db.queryOne<{ id: string }>(
        'SELECT id FROM subjects WHERE organization_id = $1 AND (LOWER(code) = LOWER($2) OR LOWER(name) = LOWER($2)) LIMIT 1',
        [req.tenantId, subKey],
      );
      if (!stu || !sub) {
        errors.push(`Row ${i + 1}: student (${stuKey}) or subject (${subKey}) not found`);
        continue;
      }
      const isAbsent =
        (absentIdx !== -1 && ['1', 'true', 'yes', 'absent', 'a'].includes((cols[absentIdx] || '').toLowerCase())) ||
        rawMarks?.toUpperCase() === 'AB';
      const numMarks = isAbsent ? null : Number(rawMarks);
      if (!isAbsent && !Number.isFinite(numMarks)) {
        errors.push(`Row ${i + 1}: invalid marks "${rawMarks}"`);
        continue;
      }

      await db.run(
        `INSERT INTO exam_marks (
           id, organization_id, exam_id, subject_id, student_id, marks_obtained,
           max_marks, passing_marks, is_absent, entered_by
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
         ON CONFLICT (organization_id, exam_id, subject_id, student_id)
         DO UPDATE SET marks_obtained = EXCLUDED.marks_obtained, is_absent = EXCLUDED.is_absent,
           updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')`,
        [
          uuidv4(),
          req.tenantId,
          req.params.id,
          sub.id,
          stu.id,
          numMarks,
          data.defaultMaxMarks,
          data.defaultPassingMarks,
          isAbsent ? 1 : 0,
          req.user!.id,
        ],
      );
      importedCount++;
    }

    res.status(201).json({ importedCount, skippedCount: errors.length, errors });
  }),
);
