import bcrypt from 'bcryptjs';
import crypto from 'node:crypto';
import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { isAdminRole, userHasPermission } from '../config/permissions.js';
import { getDb, withTransaction } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requirePermission } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { AppError, NotFoundError } from '../utils/errors.js';
import { buildPaginatedResponse, parsePagination } from '../utils/pagination.js';
import {
  allowedProgramIds,
  assertProgramAccess,
  assertStudentInScope,
  buildStudentScopeSql,
  getUserTeachingScopes,
} from '../utils/teachingScope.js';
import { assertOrgScoped, nextSequenceNo, nextStudentAdmissionNo, programDisplaySql, unlinkSafe } from '../utils/validation.js';
import { triggerAdmissionCalendarWhatsapp } from '../utils/whatsapp.js';

export const studentsRouter = Router();
studentsRouter.use(requireAuth, requireTenant);

const STUDENT_READ_PERMS = [
  'students.view',
  'students.manage',
  'students.documents.view',
  'students.documents.manage',
  'students.documents.verify',
  'admissions.view',
  'admissions.manage',
  'academics.view',
  'academics.manage',
  'attendance.students.view',
  'attendance.students.mark',
  'fees.view',
  'fees.invoices.manage',
  'fees.payments.collect',
];

const STUDENT_DETAIL_PERMS = [
  'students.view',
  'students.manage',
  'students.documents.view',
  'students.documents.manage',
  'students.documents.verify',
  'admissions.view',
  'admissions.manage',
  'fees.view',
  'fees.invoices.manage',
  'fees.payments.collect',
];

const studentSchema = z.object({
  branchId: z.string().optional(),
  sessionId: z.string().optional(),
  programId: z.string().optional(),
  cohortId: z.string().optional(),
  academicYear: z.string().optional(),
  semester: z.string().optional(),
  admissionNo: z.string().optional(),
  rollNo: z.string().optional(),
  firstName: z.string().min(1),
  lastName: z.string().min(1),
  dob: z.string().optional(),
  gender: z.string().optional(),
  bloodGroup: z.string().optional(),
  govIdNumber: z.string().optional(),
  email: z.string().email().optional().or(z.literal('')),
  phone: z.string().optional(),
  address: z.string().optional(),
  city: z.string().optional(),
  state: z.string().optional(),
  postalCode: z.string().optional(),
  previousInstitution: z.string().optional(),
  previousScore: z.string().optional(),
  admissionDate: z.string().optional(),
  status: z.enum(['active', 'alumni', 'transferred', 'suspended']).optional(),
  guardianName: z.string().optional(),
  guardianRelation: z.string().optional(),
  guardianPhone: z.string().optional(),
  guardianEmail: z.string().email().optional().or(z.literal('')),
});

studentsRouter.get(
  '/',
  requirePermission(...STUDENT_READ_PERMS),
  asyncHandler(async (req, res) => {
    const search = typeof req.query.search === 'string' ? req.query.search.trim() : null;
    const cohortId = typeof req.query.cohortId === 'string' ? req.query.cohortId : null;
    const programId = typeof req.query.programId === 'string' ? req.query.programId : null;
    const status = typeof req.query.status === 'string' ? req.query.status : null;
    const paging = parsePagination(req.query as Record<string, unknown>, 100, 500);

    const params: unknown[] = [req.tenantId];
    let whereSql = 'WHERE s.organization_id = ?';
    if (cohortId) {
      whereSql += ' AND s.cohort_id = ?';
      params.push(cohortId);
    }
    if (programId) {
      whereSql += ' AND s.program_id = ?';
      params.push(programId);
    }
    if (status) {
      whereSql += ' AND s.status = ?';
      params.push(status);
    }
    if (search) {
      whereSql += ' AND (s.first_name ILIKE ? OR s.last_name ILIKE ? OR s.admission_no ILIKE ? OR s.phone ILIKE ?)';
      const like = `%${search}%`;
      params.push(like, like, like, like);
    }

    const db = getDb();
    const user = req.user!;
    const isAdmin = isAdminRole(user.role);
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, user.id, user.role);
    if (scopeCtx.isScoped) {
      if (programId) {
        assertProgramAccess(scopeCtx, programId, 'students_view', { cohortId: cohortId || null });
      }
      const scopeSql = buildStudentScopeSql(scopeCtx, 'students_view', 's');
      whereSql += scopeSql.sql;
      params.push(...scopeSql.params);
    }
    const hasAny = (...perms: string[]) => isAdmin || perms.some((p) => userHasPermission(user, p));
    const canSeeFullProfile = hasAny(
      'students.view',
      'students.manage',
      'students.documents.view',
      'students.documents.manage',
      'students.documents.verify',
      'admissions.view',
      'admissions.manage',
      'fees.view',
      'fees.invoices.manage',
      'fees.payments.collect',
    );
    const canSeeDocsCount = hasAny(
      'students.view',
      'students.manage',
      'students.documents.view',
      'students.documents.manage',
      'students.documents.verify',
    );
    const canSeeFeeBalance = hasAny('fees.view', 'fees.invoices.manage', 'fees.payments.collect');

    const total = (await db.queryOne<{ cnt: number }>(`SELECT COUNT(*)::int AS cnt FROM students s ${whereSql}`, params))?.cnt ?? 0;

    const docsSelect = canSeeDocsCount
      ? `, (SELECT COUNT(*)::int FROM documents d
           WHERE d.organization_id = p0.organization_id AND d.entity_type = 'student' AND d.entity_id = p0.id AND d.verification_status = 'verified') AS verified_docs_count,
         (SELECT COUNT(*)::int FROM documents d
           WHERE d.organization_id = p0.organization_id AND d.entity_type = 'student' AND d.entity_id = p0.id) AS total_docs_count`
      : '';
    const feeSelect = canSeeFeeBalance
      ? `, (SELECT COALESCE(SUM(i.total_amount - i.discount_amount + i.fine_amount - i.paid_amount), 0)::double precision
           FROM fee_invoices i
           WHERE i.organization_id = p0.organization_id AND i.student_id = p0.id AND i.status != 'waived') AS pending_fee_balance`
      : '';

    const sql = canSeeFullProfile
      ? `
        WITH paged AS (
          SELECT s.*
          FROM students s
          ${whereSql}
          ORDER BY s.created_at DESC
          LIMIT ? OFFSET ?
        )
        SELECT p0.*, ${programDisplaySql('pr')} AS program_name, c.name AS cohort_name, b.name AS branch_name, ses.name AS session_name
               ${docsSelect}
               ${feeSelect}
        FROM paged p0
        LEFT JOIN academic_programs pr ON pr.id = p0.program_id
        LEFT JOIN academic_cohorts c ON c.id = p0.cohort_id
        LEFT JOIN branches b ON b.id = p0.branch_id
        LEFT JOIN academic_sessions ses ON ses.id = p0.session_id
        ORDER BY p0.created_at DESC
      `
      : `
        WITH paged AS (
          SELECT s.id, s.organization_id, s.branch_id, s.session_id, s.program_id, s.cohort_id,
                 s.academic_year, s.semester, s.admission_no, s.roll_no, s.first_name, s.last_name,
                 s.status, s.created_at
          FROM students s
          ${whereSql}
          ORDER BY s.created_at DESC
          LIMIT ? OFFSET ?
        )
        SELECT p0.*, ${programDisplaySql('pr')} AS program_name, c.name AS cohort_name, b.name AS branch_name, ses.name AS session_name
        FROM paged p0
        LEFT JOIN academic_programs pr ON pr.id = p0.program_id
        LEFT JOIN academic_cohorts c ON c.id = p0.cohort_id
        LEFT JOIN branches b ON b.id = p0.branch_id
        LEFT JOIN academic_sessions ses ON ses.id = p0.session_id
        ORDER BY p0.created_at DESC
      `;
    const items = await db.query(sql, [...params, paging.limit, paging.offset]);
    res.json(buildPaginatedResponse(items, total, paging));
  }),
);

// Promotion history list (placed before /:id so static route takes precedence)
studentsRouter.get(
  '/promotions',
  requirePermission(...STUDENT_READ_PERMS),
  asyncHandler(async (req, res) => {
    const items = await getDb().query(
      `SELECT sp.*,
              s.admission_no, s.first_name, s.last_name,
              fs.name AS from_session_name, ts.name AS to_session_name,
              fp.name AS from_program_name, tp.name AS to_program_name,
              fc.name AS from_cohort_name, tc.name AS to_cohort_name,
              u.full_name AS promoted_by_name
       FROM student_promotions sp
       JOIN students s ON s.id = sp.student_id
       LEFT JOIN academic_sessions fs ON fs.id = sp.from_session_id
       LEFT JOIN academic_sessions ts ON ts.id = sp.to_session_id
       LEFT JOIN academic_programs fp ON fp.id = sp.from_program_id
       LEFT JOIN academic_programs tp ON tp.id = sp.to_program_id
       LEFT JOIN academic_cohorts fc ON fc.id = sp.from_cohort_id
       LEFT JOIN academic_cohorts tc ON tc.id = sp.to_cohort_id
       LEFT JOIN users u ON u.id = sp.promoted_by
       WHERE sp.organization_id = $1
       ORDER BY sp.created_at DESC
       LIMIT 300`,
      [req.tenantId],
    );
    res.json({ items });
  }),
);

studentsRouter.get(
  '/:id',
  requirePermission(...STUDENT_DETAIL_PERMS),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const user = req.user!;
    const isAdmin = isAdminRole(user.role);
    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, user.id, user.role);
    await assertStudentInScope(db, scopeCtx, req.tenantId!, req.params.id as string, 'students_view');
    const hasAny = (...perms: string[]) => isAdmin || perms.some((p) => userHasPermission(user, p));
    const canViewProfile = hasAny('students.view', 'students.manage', 'admissions.view', 'admissions.manage');
    const canViewDocs = hasAny('students.view', 'students.manage', 'students.documents.view', 'students.documents.manage', 'students.documents.verify');
    const canViewFees = hasAny('fees.view', 'fees.invoices.manage', 'fees.payments.collect');
    const canViewAttendance = hasAny('students.view', 'students.manage', 'attendance.students.view', 'attendance.students.mark');

    const student = await db.queryOne<Record<string, unknown>>(
      `SELECT s.*, ${programDisplaySql('p')} AS program_name, c.name AS cohort_name, b.name AS branch_name, ses.name AS session_name
       FROM students s
       LEFT JOIN academic_programs p ON p.id = s.program_id
       LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
       LEFT JOIN branches b ON b.id = s.branch_id
       LEFT JOIN academic_sessions ses ON ses.id = s.session_id
       WHERE s.id = $1 AND s.organization_id = $2`,
      [req.params.id, req.tenantId],
    );

    if (!student) throw new NotFoundError('Student not found');
    if (!canViewProfile) {
      delete student.gov_id_number;
      delete student.address;
    }

    const guardians = canViewProfile
      ? await db.query('SELECT * FROM student_guardians WHERE student_id = $1 AND organization_id = $2 ORDER BY is_primary DESC', [
          req.params.id,
          req.tenantId,
        ])
      : [];

    const documents = canViewDocs
      ? await db.query(
          "SELECT * FROM documents WHERE entity_type = 'student' AND entity_id = $1 AND organization_id = $2 ORDER BY created_at DESC",
          [req.params.id, req.tenantId],
        )
      : [];

    const invoices = canViewFees
      ? await db.query('SELECT * FROM fee_invoices WHERE student_id = $1 AND organization_id = $2 ORDER BY created_at DESC', [
          req.params.id,
          req.tenantId,
        ])
      : [];

    const payments = canViewFees
      ? await db.query('SELECT * FROM fee_payments WHERE student_id = $1 AND organization_id = $2 ORDER BY paid_at DESC', [
          req.params.id,
          req.tenantId,
        ])
      : [];

    const attendanceSummary = canViewAttendance
      ? await db.queryOne(
          `SELECT COUNT(*)::int AS total_days,
                  COALESCE(SUM(CASE WHEN status IN ('present', 'late') THEN 1 ELSE 0 END), 0)::int AS attended_days,
                  COALESCE(SUM(CASE WHEN status = 'absent' THEN 1 ELSE 0 END), 0)::int AS absent_days
           FROM student_attendance
           WHERE student_id = $1 AND organization_id = $2`,
          [req.params.id, req.tenantId],
        )
      : null;

    res.json({
      student,
      guardians,
      documents,
      invoices,
      payments,
      attendanceSummary,
    });
  }),
);

studentsRouter.post(
  '/',
  requirePermission('students.manage'),
  asyncHandler(async (req, res) => {
    const data = studentSchema.parse(req.body);
    const id = uuidv4();
    await withTransaction(async (db) => {
      const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
      assertProgramAccess(scopeCtx, data.programId, 'students_manage', { cohortId: data.cohortId });
      await assertOrgScoped(db, 'branches', data.branchId, req.tenantId!, 'Branch');
      await assertOrgScoped(db, 'academic_sessions', data.sessionId, req.tenantId!, 'Academic session');
      await assertOrgScoped(db, 'academic_programs', data.programId, req.tenantId!, 'Program');
      await assertOrgScoped(db, 'academic_cohorts', data.cohortId, req.tenantId!, 'Cohort');

      const admissionNo = data.admissionNo?.trim() || (await nextStudentAdmissionNo(db, req.tenantId!));
      await db.run(
        `INSERT INTO students (
           id, organization_id, branch_id, session_id, program_id, cohort_id,
           academic_year, semester, admission_no, roll_no, first_name, last_name, dob, gender, blood_group,
           gov_id_number, email, phone, address, city, state, postal_code,
           previous_institution, previous_score, admission_date, status
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19, $20, $21, $22, $23, $24, $25, $26)`,
        [
          id,
          req.tenantId,
          data.branchId || null,
          data.sessionId || null,
          data.programId || null,
          data.cohortId || null,
          data.academicYear || null,
          data.semester || null,
          admissionNo,
          data.rollNo || null,
          data.firstName.trim(),
          data.lastName.trim(),
          data.dob || null,
          data.gender || null,
          data.bloodGroup || null,
          data.govIdNumber || null,
          data.email || null,
          data.phone || null,
          data.address || null,
          data.city || null,
          data.state || null,
          data.postalCode || null,
          data.previousInstitution || null,
          data.previousScore || null,
          data.admissionDate || new Date().toISOString().slice(0, 10),
          data.status || 'active',
        ],
      );

      if (data.guardianName && data.guardianPhone) {
        await db.run(
          `INSERT INTO student_guardians (id, organization_id, student_id, full_name, relation, phone, email, is_primary)
           VALUES ($1, $2, $3, $4, $5, $6, $7, 1)`,
          [uuidv4(), req.tenantId, id, data.guardianName.trim(), data.guardianRelation || 'Guardian', data.guardianPhone.trim(), data.guardianEmail || null],
        );
      }
    });
    const createdStudent = await getDb().queryOne<{
      id: string;
      first_name: string;
      last_name: string;
      admission_no: string;
      phone: string | null;
      session_id: string | null;
    }>('SELECT * FROM students WHERE id = $1', [id]);

    let calendarWhatsapp: unknown = null;
    if (createdStudent) {
      const baseUrl = `${req.protocol}://${req.get('host')}`;
      calendarWhatsapp = await triggerAdmissionCalendarWhatsapp({
        organizationId: req.tenantId!,
        studentId: createdStudent.id,
        studentName: `${createdStudent.first_name} ${createdStudent.last_name}`.trim(),
        admissionNo: createdStudent.admission_no,
        phone: createdStudent.phone,
        sessionId: createdStudent.session_id,
        sentBy: req.user!.id,
        baseUrl,
      }).catch(() => null);
    }

    res.status(201).json({ item: createdStudent, calendarWhatsapp });
  }),
);

studentsRouter.patch(
  '/:id',
  requirePermission('students.manage'),
  asyncHandler(async (req, res) => {
    const data = studentSchema.partial().parse(req.body);
    const db = getDb();
    const existing = await db.queryOne<{
      id: string;
      academic_year: string | null;
      semester: string | null;
      roll_no: string | null;
      dob: string | null;
      gender: string | null;
      blood_group: string | null;
      gov_id_number: string | null;
      email: string | null;
      address: string | null;
      city: string | null;
      state: string | null;
      postal_code: string | null;
      previous_institution: string | null;
      previous_score: string | null;
    }>(
      `SELECT id, academic_year, semester, roll_no, dob, gender, blood_group, gov_id_number,
              email, address, city, state, postal_code, previous_institution, previous_score
       FROM students WHERE id = $1 AND organization_id = $2`,
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Student not found');

    const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
    await assertStudentInScope(db, scopeCtx, req.tenantId!, req.params.id as string, 'students_manage');
    if (data.programId) {
      assertProgramAccess(scopeCtx, data.programId, 'students_manage', { cohortId: data.cohortId });
    }

    await assertOrgScoped(db, 'branches', data.branchId, req.tenantId!, 'Branch');
    await assertOrgScoped(db, 'academic_sessions', data.sessionId, req.tenantId!, 'Academic session');
    await assertOrgScoped(db, 'academic_programs', data.programId, req.tenantId!, 'Program');
    await assertOrgScoped(db, 'academic_cohorts', data.cohortId, req.tenantId!, 'Cohort');

    const nextNullable = (val: string | undefined, prev: string | null) =>
      val === undefined ? prev : val.trim() || null;

    await db.run(
      `UPDATE students SET
         branch_id = COALESCE($1, branch_id),
         session_id = COALESCE($2, session_id),
         program_id = COALESCE($3, program_id),
         cohort_id = COALESCE($4, cohort_id),
         academic_year = $5,
         semester = $6,
         admission_no = COALESCE($7, admission_no),
         roll_no = $8,
         first_name = COALESCE($9, first_name),
         last_name = COALESCE($10, last_name),
         dob = $11,
         gender = $12,
         blood_group = $13,
         gov_id_number = $14,
         email = $15,
         phone = COALESCE($16, phone),
         address = $17,
         city = $18,
         state = $19,
         postal_code = $20,
         previous_institution = $21,
         previous_score = $22,
         admission_date = COALESCE($23, admission_date),
         status = COALESCE($24, status)
       WHERE id = $25 AND organization_id = $26`,
      [
        data.branchId ?? null,
        data.sessionId ?? null,
        data.programId ?? null,
        data.cohortId ?? null,
        nextNullable(data.academicYear, existing.academic_year),
        nextNullable(data.semester, existing.semester),
        data.admissionNo?.trim() || null,
        nextNullable(data.rollNo, existing.roll_no),
        data.firstName?.trim() || null,
        data.lastName?.trim() || null,
        nextNullable(data.dob, existing.dob),
        nextNullable(data.gender, existing.gender),
        nextNullable(data.bloodGroup, existing.blood_group),
        nextNullable(data.govIdNumber, existing.gov_id_number),
        nextNullable(data.email, existing.email),
        data.phone?.trim() || null,
        nextNullable(data.address, existing.address),
        nextNullable(data.city, existing.city),
        nextNullable(data.state, existing.state),
        nextNullable(data.postalCode, existing.postal_code),
        nextNullable(data.previousInstitution, existing.previous_institution),
        nextNullable(data.previousScore, existing.previous_score),
        data.admissionDate ?? null,
        data.status ?? null,
        req.params.id,
        req.tenantId,
      ],
    );
    res.json({ item: await db.queryOne('SELECT * FROM students WHERE id = $1', [req.params.id]) });
  }),
);

studentsRouter.post(
  '/:id/guardians',
  requirePermission('students.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      fullName: z.string().min(2),
      relation: z.string().min(2),
      phone: z.string().min(6),
      email: z.string().email().optional().or(z.literal('')),
      occupation: z.string().optional(),
      isPrimary: z.boolean().optional(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const student = await db.queryOne('SELECT id FROM students WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (!student) throw new NotFoundError('Student not found');
    const id = uuidv4();
    await db.run(
      `INSERT INTO student_guardians (id, organization_id, student_id, full_name, relation, phone, email, occupation, is_primary)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
      [
        id,
        req.tenantId,
        req.params.id,
        data.fullName.trim(),
        data.relation.trim(),
        data.phone.trim(),
        data.email || null,
        data.occupation || null,
        data.isPrimary ? 1 : 0,
      ],
    );
    res.status(201).json({ item: await db.queryOne('SELECT * FROM student_guardians WHERE id = $1', [id]) });
  }),
);

studentsRouter.delete(
  '/:id',
  requirePermission('students.manage'),
  asyncHandler(async (req, res) => {
    let docPaths: string[] = [];
    const deleted = await withTransaction(async (db) => {
      const scopeCtx = await getUserTeachingScopes(db, req.tenantId!, req.user!.id, req.user!.role);
      await assertStudentInScope(db, scopeCtx, req.tenantId!, req.params.id as string, 'students_manage');
      docPaths = (
        await db.query<{ stored_path: string }>(
          "SELECT stored_path FROM documents WHERE entity_type = 'student' AND entity_id = $1 AND organization_id = $2",
          [req.params.id, req.tenantId],
        )
      ).map((d) => d.stored_path);

      await db.run(
        "DELETE FROM documents WHERE entity_type = 'student' AND entity_id = $1 AND organization_id = $2",
        [req.params.id, req.tenantId],
      );
      const stuRow = await db.queryOne<{ user_id: string | null }>(
        'SELECT user_id FROM students WHERE id = $1 AND organization_id = $2',
        [req.params.id, req.tenantId],
      );
      const info = await db.run('DELETE FROM students WHERE id = $1 AND organization_id = $2', [
        req.params.id,
        req.tenantId,
      ]);
      if (stuRow?.user_id) {
        await db.run("DELETE FROM users WHERE id = $1 AND organization_id = $2 AND role = 'student'", [
          stuRow.user_id,
          req.tenantId,
        ]);
      }
      return info.rowCount;
    });
    if (deleted === 0) throw new NotFoundError('Student not found');
    for (const p of docPaths) {
      unlinkSafe(p);
    }
    res.json({ deleted: true });
  }),
);

// Bulk & Selective Student Session/Class Promotion
studentsRouter.post(
  '/promote',
  requirePermission('students.manage', 'academics.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      studentIds: z.array(z.string().min(1)).max(500).default([]),
      fromSessionId: z.string().optional().nullable(),
      toSessionId: z.string().min(1),
      fromProgramId: z.string().optional().nullable(),
      toProgramId: z.string().min(1),
      fromCohortId: z.string().optional().nullable(),
      toCohortId: z.string().optional().nullable(),
      unselectedAction: z.enum(['keep', 'retained', 'alumni']).default('keep'),
      remarks: z.string().max(400).optional().nullable(),
    });
    const data = schema.parse(req.body);
    if (data.studentIds.length === 0 && data.unselectedAction === 'keep') {
      throw new AppError('Select at least one student to promote', 400, 'NO_STUDENTS_SELECTED');
    }

    const summary = await withTransaction(async (db) => {
      await assertOrgScoped(db, 'academic_sessions', data.toSessionId, req.tenantId!, 'Target session');
      await assertOrgScoped(db, 'academic_programs', data.toProgramId, req.tenantId!, 'Target program');
      await assertOrgScoped(db, 'academic_cohorts', data.toCohortId ?? undefined, req.tenantId!, 'Target cohort');

      const targetSession = await db.queryOne<{ name: string }>('SELECT name FROM academic_sessions WHERE id = $1', [
        data.toSessionId,
      ]);

      let promotedCount = 0;
      let retainedCount = 0;
      let alumniCount = 0;

      for (const studentId of data.studentIds) {
        const stu = await db.queryOne<{
          id: string;
          session_id: string | null;
          program_id: string | null;
          cohort_id: string | null;
        }>('SELECT id, session_id, program_id, cohort_id FROM students WHERE id = $1 AND organization_id = $2', [
          studentId,
          req.tenantId,
        ]);
        if (!stu) throw new NotFoundError(`Student ${studentId} not found in organization`);

        await db.run(
          `UPDATE students SET
             session_id = $1,
             program_id = $2,
             cohort_id = $3,
             academic_year = COALESCE($4, academic_year),
             status = 'active'
           WHERE id = $5 AND organization_id = $6`,
          [
            data.toSessionId,
            data.toProgramId,
            data.toCohortId || null,
            targetSession?.name || null,
            studentId,
            req.tenantId,
          ],
        );

        await db.run(
          `INSERT INTO student_promotions (
             id, organization_id, student_id, from_session_id, to_session_id,
             from_program_id, to_program_id, from_cohort_id, to_cohort_id, action, remarks, promoted_by
           ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, 'promoted', $10, $11)`,
          [
            uuidv4(),
            req.tenantId,
            studentId,
            data.fromSessionId || stu.session_id,
            data.toSessionId,
            data.fromProgramId || stu.program_id,
            data.toProgramId,
            data.fromCohortId || stu.cohort_id,
            data.toCohortId || null,
            data.remarks?.trim() || null,
            req.user!.id,
          ],
        );
        promotedCount++;
      }

      if (data.unselectedAction !== 'keep' && data.fromProgramId) {
        const scopeClauses = ["organization_id = $1", "status = 'active'", "program_id = $2"];
        const scopeParams: unknown[] = [req.tenantId, data.fromProgramId];
        if (data.fromSessionId) {
          scopeParams.push(data.fromSessionId);
          scopeClauses.push(`session_id = $${scopeParams.length}`);
        }
        if (data.fromCohortId) {
          scopeParams.push(data.fromCohortId);
          scopeClauses.push(`cohort_id = $${scopeParams.length}`);
        }
        const cohortStudents = await db.query<{
          id: string;
          session_id: string | null;
          program_id: string | null;
          cohort_id: string | null;
        }>(`SELECT id, session_id, program_id, cohort_id FROM students WHERE ${scopeClauses.join(' AND ')}`, scopeParams);

        const selectedSet = new Set(data.studentIds);
        const remaining = cohortStudents.filter((s) => !selectedSet.has(s.id));

        for (const rem of remaining) {
          if (data.unselectedAction === 'alumni') {
            await db.run(
              `UPDATE students SET status = 'graduated'
               WHERE id = $1 AND organization_id = $2`,
              [rem.id, req.tenantId],
            );
            alumniCount++;
          } else {
            await db.run(
              `UPDATE students SET session_id = $1
               WHERE id = $2 AND organization_id = $3`,
              [data.toSessionId, rem.id, req.tenantId],
            );
            retainedCount++;
          }

          await db.run(
            `INSERT INTO student_promotions (
               id, organization_id, student_id, from_session_id, to_session_id,
               from_program_id, to_program_id, from_cohort_id, to_cohort_id, action, remarks, promoted_by
             ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)`,
            [
              uuidv4(),
              req.tenantId,
              rem.id,
              rem.session_id,
              data.unselectedAction === 'alumni' ? rem.session_id : data.toSessionId,
              rem.program_id,
              rem.program_id,
              rem.cohort_id,
              rem.cohort_id,
              data.unselectedAction,
              data.remarks?.trim() || null,
              req.user!.id,
            ],
          );
        }
      }

      return { promotedCount, retainedCount, alumniCount };
    });

    res.status(201).json(summary);
  }),
);

// Provision or Reset Student App Login Accounts (Single + Bulk)
studentsRouter.post(
  '/:id/portal-account',
  requirePermission('students.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      loginId: z.string().min(2).max(80).optional(),
      password: z.string().min(6).max(200).optional(),
    });
    const data = schema.parse(req.body || {});
    const db = getDb();
    const stu = await db.queryOne<{
      id: string;
      user_id: string | null;
      branch_id: string | null;
      admission_no: string;
      first_name: string;
      last_name: string;
      email: string | null;
      phone: string | null;
    }>('SELECT * FROM students WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    if (!stu) throw new NotFoundError('Student not found');

    const loginId = (data.loginId?.trim() || stu.admission_no).toLowerCase();
    const rawPassword = data.password || `Stu@${stu.admission_no.slice(-4).padStart(4, '0')}`;
    const passwordHash = await bcrypt.hash(rawPassword, 10);
    const fullName = `${stu.first_name} ${stu.last_name}`.trim();

    if (stu.user_id) {
      await db.run(
        `UPDATE users SET login_id = $1, password_hash = $2, must_change_password = 1, is_active = 1,
           token_version = token_version + 1
         WHERE id = $3 AND organization_id = $4`,
        [loginId, passwordHash, stu.user_id, req.tenantId],
      );
      res.json({
        updated: true,
        userId: stu.user_id,
        studentId: stu.id,
        loginId,
        temporaryPassword: rawPassword,
      });
      return;
    }

    const userId = uuidv4();
    const syntheticEmail =
      stu.email?.trim() &&
      !(await db.queryOne('SELECT id FROM users WHERE LOWER(email) = LOWER($1)', [stu.email.trim()]))
        ? stu.email.trim().toLowerCase()
        : `${loginId.toLowerCase().replace(/[^a-z0-9._-]/g, '-')}@student.elvyntra.local`;

    await withTransaction(async (tx) => {
      await tx.run(
        `INSERT INTO users (
           id, organization_id, branch_id, email, login_id, password_hash, full_name,
           role, modules_json, permissions_json, phone, is_active, must_change_password
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, 'student', $8, $9, $10, 1, 1)`,
        [
          userId,
          req.tenantId,
          stu.branch_id || null,
          syntheticEmail,
          loginId,
          passwordHash,
          fullName,
          JSON.stringify(['student_portal']),
          JSON.stringify(['student_portal.access']),
          stu.phone || null,
        ],
      );
      await tx.run('UPDATE students SET user_id = $1 WHERE id = $2 AND organization_id = $3', [
        userId,
        stu.id,
        req.tenantId,
      ]);
    });

    res.status(201).json({
      created: true,
      userId,
      studentId: stu.id,
      loginId,
      email: syntheticEmail,
      temporaryPassword: rawPassword,
    });
  }),
);

studentsRouter.post(
  '/bulk-portal-accounts',
  requirePermission('students.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      programId: z.string().optional(),
      cohortId: z.string().optional(),
      studentIds: z.array(z.string().min(1)).max(500).optional(),
      commonPassword: z.string().min(6).max(200).optional(),
      defaultPassword: z.string().min(6).max(200).optional(),
      resetExisting: z.boolean().default(true),
    });
    const data = schema.parse(req.body || {});
    const db = getDb();

    const clauses = ["organization_id = $1", "status = 'active'"];
    if (!data.resetExisting) {
      clauses.push('user_id IS NULL');
    }
    const params: unknown[] = [req.tenantId];
    if (data.programId) {
      params.push(data.programId);
      clauses.push(`program_id = $${params.length}`);
    }
    if (data.cohortId) {
      params.push(data.cohortId);
      clauses.push(`cohort_id = $${params.length}`);
    }
    if (data.studentIds && data.studentIds.length > 0) {
      clauses.push(`id IN (${data.studentIds.map((_s, idx) => `$${params.length + idx + 1}`).join(',')})`);
      params.push(...data.studentIds);
    }

    const candidates = await db.query<{
      id: string;
      user_id: string | null;
      branch_id: string | null;
      admission_no: string;
      first_name: string;
      last_name: string;
      email: string | null;
      phone: string | null;
    }>(
      `SELECT id, user_id, branch_id, admission_no, first_name, last_name, email, phone
       FROM students WHERE ${clauses.join(' AND ')}
       ORDER BY admission_no ASC LIMIT 300`,
      params,
    );

    const commonPassword =
      data.commonPassword?.trim() ||
      data.defaultPassword?.trim() ||
      `Class@${crypto.randomInt(1000, 9999)}`;
    const passwordHash = await bcrypt.hash(commonPassword, 10);

    let createdCount = 0;
    let updatedCount = 0;
    const credentials: Array<{ studentId: string; studentName: string; loginId: string; password: string }> = [];

    await withTransaction(async (tx) => {
      for (const stu of candidates) {
        const loginId = stu.admission_no.toLowerCase();
        const studentName = `${stu.first_name} ${stu.last_name}`.trim();

        if (stu.user_id) {
          await tx.run(
            `UPDATE users
             SET login_id = $1, password_hash = $2, must_change_password = 1, is_active = 1,
                 token_version = token_version + 1
             WHERE id = $3 AND organization_id = $4`,
            [loginId, passwordHash, stu.user_id, req.tenantId],
          );
          updatedCount++;
        } else {
          const userId = uuidv4();
          const existingEmail = stu.email?.trim()
            ? await tx.queryOne('SELECT id FROM users WHERE LOWER(email) = LOWER($1)', [stu.email.trim()])
            : null;
          const syntheticEmail =
            stu.email?.trim() && !existingEmail
              ? stu.email.trim().toLowerCase()
              : `${loginId.replace(/[^a-z0-9._-]/g, '-')}-${userId.slice(0, 4)}@student.elvyntra.local`;

          await tx.run(
            `INSERT INTO users (
               id, organization_id, branch_id, email, login_id, password_hash, full_name,
               role, modules_json, permissions_json, phone, is_active, must_change_password
             ) VALUES ($1, $2, $3, $4, $5, $6, $7, 'student', $8, $9, $10, 1, 1)`,
            [
              userId,
              req.tenantId,
              stu.branch_id || null,
              syntheticEmail,
              loginId,
              passwordHash,
              studentName,
              JSON.stringify(['student_portal']),
              JSON.stringify(['student_portal.access']),
              stu.phone || null,
            ],
          );
          await tx.run('UPDATE students SET user_id = $1 WHERE id = $2', [userId, stu.id]);
          createdCount++;
        }

        credentials.push({
          studentId: stu.id,
          studentName,
          loginId,
          password: commonPassword,
        });
      }
    });

    res.status(201).json({
      createdCount,
      updatedCount,
      commonPassword,
      credentials,
    });
  }),
);

// Bulk CSV Student Import
studentsRouter.post(
  '/import-csv',
  requirePermission('students.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      csvText: z.string().min(5).max(500000),
      branchId: z.string().optional().nullable(),
      sessionId: z.string().optional().nullable(),
      programId: z.string().optional().nullable(),
      cohortId: z.string().optional().nullable(),
    });
    const data = schema.parse(req.body);
    const lines = data.csvText
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter(Boolean);
    if (lines.length < 2) {
      throw new AppError('CSV must contain a header row and at least one student row', 400, 'EMPTY_CSV');
    }

    const headers = lines[0].split(',').map((h) => h.trim().toLowerCase());
    const idx = (names: string[]) => headers.findIndex((h) => names.includes(h));
    const firstIdx = idx(['first_name', 'firstname', 'name']);
    const lastIdx = idx(['last_name', 'lastname']);
    const admIdx = idx(['admission_no', 'admissionno']);
    const rollIdx = idx(['roll_no', 'rollno']);
    const phoneIdx = idx(['phone', 'mobile']);
    const emailIdx = idx(['email']);
    const gNameIdx = idx(['guardian_name', 'parent_name']);
    const gPhoneIdx = idx(['guardian_phone', 'parent_phone']);

    if (firstIdx === -1) {
      throw new AppError('CSV header must include first_name (or name)', 400, 'INVALID_CSV_HEADERS');
    }

    let importedCount = 0;
    const errors: string[] = [];

    await withTransaction(async (db) => {
      await assertOrgScoped(db, 'branches', data.branchId ?? undefined, req.tenantId!, 'Branch');
      await assertOrgScoped(db, 'academic_sessions', data.sessionId ?? undefined, req.tenantId!, 'Academic session');
      await assertOrgScoped(db, 'academic_programs', data.programId ?? undefined, req.tenantId!, 'Program');
      await assertOrgScoped(db, 'academic_cohorts', data.cohortId ?? undefined, req.tenantId!, 'Cohort');

      for (let i = 1; i < lines.length; i++) {
        const cols = lines[i].split(',').map((c) => c.trim());
        const rawFirst = cols[firstIdx];
        if (!rawFirst) {
          errors.push(`Row ${i + 1}: missing name`);
          continue;
        }
        const parts = rawFirst.split(/\s+/);
        const firstName = lastIdx === -1 && parts.length > 1 ? parts[0] : rawFirst;
        const lastName =
          lastIdx !== -1 && cols[lastIdx]
            ? cols[lastIdx]
            : parts.length > 1
              ? parts.slice(1).join(' ')
              : '-';

        const stuId = uuidv4();
        const admissionNo =
          admIdx !== -1 && cols[admIdx]
            ? cols[admIdx]
            : await nextStudentAdmissionNo(db, req.tenantId!);

        await db.run(
          `INSERT INTO students (
             id, organization_id, branch_id, session_id, program_id, cohort_id,
             admission_no, roll_no, first_name, last_name, email, phone, admission_date, status
           ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, 'active')`,
          [
            stuId,
            req.tenantId,
            data.branchId || null,
            data.sessionId || null,
            data.programId || null,
            data.cohortId || null,
            admissionNo,
            rollIdx !== -1 ? cols[rollIdx] || null : null,
            firstName,
            lastName,
            emailIdx !== -1 ? cols[emailIdx] || null : null,
            phoneIdx !== -1 ? cols[phoneIdx] || null : null,
            new Date().toISOString().slice(0, 10),
          ],
        );

        const gName = gNameIdx !== -1 ? cols[gNameIdx] : '';
        const gPhone = gPhoneIdx !== -1 ? cols[gPhoneIdx] : '';
        if (gName && gPhone) {
          await db.run(
            `INSERT INTO student_guardians (id, organization_id, student_id, full_name, relation, phone, is_primary)
             VALUES ($1, $2, $3, $4, 'Guardian', $5, 1)`,
            [uuidv4(), req.tenantId, stuId, gName, gPhone],
          );
        }
        importedCount++;
      }
    });

    res.status(201).json({ importedCount, skippedCount: errors.length, errors });
  }),
);
