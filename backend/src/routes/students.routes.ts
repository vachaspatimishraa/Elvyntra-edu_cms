import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { isAdminRole, userHasPermission } from '../config/permissions.js';
import { getDb, withTransaction } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requirePermission } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { NotFoundError } from '../utils/errors.js';
import { buildPaginatedResponse, parsePagination } from '../utils/pagination.js';
import { assertOrgScoped, nextSequenceNo, programDisplaySql, unlinkSafe } from '../utils/validation.js';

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

studentsRouter.get(
  '/:id',
  requirePermission(...STUDENT_DETAIL_PERMS),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const user = req.user!;
    const isAdmin = isAdminRole(user.role);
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
      await assertOrgScoped(db, 'branches', data.branchId, req.tenantId!, 'Branch');
      await assertOrgScoped(db, 'academic_sessions', data.sessionId, req.tenantId!, 'Academic session');
      await assertOrgScoped(db, 'academic_programs', data.programId, req.tenantId!, 'Program');
      await assertOrgScoped(db, 'academic_cohorts', data.cohortId, req.tenantId!, 'Cohort');

      const admissionNo = data.admissionNo?.trim() || (await nextSequenceNo(db, 'students', 'admission_no', req.tenantId!, 'ADM'));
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
    res.status(201).json({ item: await getDb().queryOne('SELECT * FROM students WHERE id = $1', [id]) });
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
      const info = await db.run('DELETE FROM students WHERE id = $1 AND organization_id = $2', [
        req.params.id,
        req.tenantId,
      ]);
      return info.rowCount;
    });
    if (deleted === 0) throw new NotFoundError('Student not found');
    for (const p of docPaths) {
      unlinkSafe(p);
    }
    res.json({ deleted: true });
  }),
);
