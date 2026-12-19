import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { getDb, withTransaction } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requirePermission } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { AppError, NotFoundError } from '../utils/errors.js';
import { buildPaginatedResponse, parsePagination } from '../utils/pagination.js';
import { assertOrgScoped, nextSequenceNo, nextStudentAdmissionNo, programDisplaySql } from '../utils/validation.js';
import { triggerAdmissionCalendarWhatsapp } from '../utils/whatsapp.js';

export const admissionsRouter = Router();
admissionsRouter.use(requireAuth, requireTenant);

admissionsRouter.get(
  '/summary',
  requirePermission('leads.view', 'leads.manage', 'admissions.view', 'admissions.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const orgId = req.tenantId!;
    const scope = typeof req.query.scope === 'string' ? req.query.scope : null;
    const today = new Date().toISOString().slice(0, 10);

    const scopeFilter =
      scope === 'leads'
        ? " AND stage IN ('new', 'contacted', 'counseling_scheduled', 'lost')"
        : scope === 'admissions'
          ? " AND stage IN ('applied', 'approved', 'enrolled')"
          : '';

    const byStage = await db.query<{ stage: string; cnt: number }>(
      `SELECT stage, COUNT(*)::int AS cnt
       FROM admission_inquiries
       WHERE organization_id = $1 ${scopeFilter}
       GROUP BY stage`,
      [orgId],
    );

    const bySource = await db.query<{ source: string; cnt: number }>(
      `SELECT source, COUNT(*)::int AS cnt
       FROM admission_inquiries
       WHERE organization_id = $1 ${scopeFilter}
       GROUP BY source`,
      [orgId],
    );

    const dueFollowups = await db.queryOne<{ cnt: number }>(
      `SELECT COUNT(DISTINCT f.inquiry_id)::int AS cnt
       FROM inquiry_followups f
       JOIN admission_inquiries i ON i.id = f.inquiry_id
       WHERE f.organization_id = $1
         AND i.stage NOT IN ('enrolled', 'lost')
         ${scope === 'leads' ? "AND i.stage IN ('new', 'contacted', 'counseling_scheduled')" : scope === 'admissions' ? "AND i.stage IN ('applied', 'approved')" : ''}
         AND f.next_followup_at IS NOT NULL
         AND substr(f.next_followup_at, 1, 10) <= $2`,
      [orgId, today],
    );

    const total = byStage.reduce((a, b) => a + b.cnt, 0);
    const enrolled = byStage.find((s) => s.stage === 'enrolled')?.cnt || 0;
    const approved = byStage.find((s) => s.stage === 'approved')?.cnt || 0;
    const conversionRate = total > 0 ? Math.round((enrolled / total) * 1000) / 10 : 0;

    res.json({
      total,
      enrolled,
      approved,
      conversionRate,
      dueFollowups: dueFollowups?.cnt || 0,
      byStage,
      bySource,
    });
  }),
);

admissionsRouter.get(
  '/counselors',
  requirePermission('leads.view', 'leads.manage', 'admissions.view', 'admissions.manage'),
  asyncHandler(async (req, res) => {
    const items = await getDb().query(
      `SELECT id, full_name, role, email
       FROM users
       WHERE organization_id = $1 AND is_active = 1
       ORDER BY full_name ASC`,
      [req.tenantId],
    );
    res.json({ items });
  }),
);

admissionsRouter.get(
  '/inquiries',
  requirePermission('leads.view', 'leads.manage', 'admissions.view', 'admissions.manage'),
  asyncHandler(async (req, res) => {
    const scope = typeof req.query.scope === 'string' ? req.query.scope : null;
    const stage = typeof req.query.stage === 'string' ? req.query.stage : null;
    const source = typeof req.query.source === 'string' ? req.query.source : null;
    const counselorId = typeof req.query.counselorId === 'string' ? req.query.counselorId : null;
    const search = typeof req.query.search === 'string' ? req.query.search.trim() : null;
    const dueOnly = req.query.dueOnly === 'true';
    const paging = parsePagination(req.query as Record<string, unknown>, 100, 500);

    const params: unknown[] = [req.tenantId];
    let whereSql = 'WHERE i.organization_id = ?';
    if (scope === 'leads') {
      whereSql += " AND i.stage IN ('new', 'contacted', 'counseling_scheduled', 'lost')";
    } else if (scope === 'admissions') {
      whereSql += " AND i.stage IN ('applied', 'approved', 'enrolled')";
    }
    if (stage) {
      whereSql += ' AND i.stage = ?';
      params.push(stage);
    }
    if (source) {
      whereSql += ' AND i.source = ?';
      params.push(source);
    }
    if (counselorId) {
      whereSql += ' AND i.assigned_counselor_id = ?';
      params.push(counselorId);
    }
    if (search) {
      whereSql += ' AND (i.applicant_name ILIKE ? OR i.guardian_name ILIKE ? OR i.phone ILIKE ? OR i.inquiry_no ILIKE ?)';
      const like = `%${search}%`;
      params.push(like, like, like, like);
    }
    if (dueOnly) {
      const today = new Date().toISOString().slice(0, 10);
      whereSql += ` AND i.stage NOT IN ('enrolled', 'lost') AND EXISTS (
        SELECT 1 FROM inquiry_followups f
        WHERE f.organization_id = i.organization_id AND f.inquiry_id = i.id AND f.next_followup_at IS NOT NULL AND substr(f.next_followup_at, 1, 10) <= ?
      )`;
      params.push(today);
    }

    const db = getDb();
    const total = (await db.queryOne<{ cnt: number }>(`SELECT COUNT(*)::int AS cnt FROM admission_inquiries i ${whereSql}`, params))?.cnt ?? 0;

    const sql = `
      WITH paged AS (
        SELECT i.*
        FROM admission_inquiries i
        ${whereSql}
        ORDER BY i.updated_at DESC, i.created_at DESC
        LIMIT ? OFFSET ?
      )
      SELECT p0.*, ${programDisplaySql('p')} AS target_program_name, c.name AS target_cohort_name, s.name AS target_session_name,
             u.full_name AS counselor_name,
             (SELECT COUNT(*)::int FROM inquiry_followups f WHERE f.organization_id = p0.organization_id AND f.inquiry_id = p0.id) AS followup_count,
             (SELECT f.next_followup_at FROM inquiry_followups f
              WHERE f.organization_id = p0.organization_id AND f.inquiry_id = p0.id AND f.next_followup_at IS NOT NULL
              ORDER BY f.created_at DESC LIMIT 1) AS next_followup_at,
             (SELECT f.summary FROM inquiry_followups f
              WHERE f.organization_id = p0.organization_id AND f.inquiry_id = p0.id
              ORDER BY f.created_at DESC LIMIT 1) AS last_followup_summary
      FROM paged p0
      LEFT JOIN academic_programs p ON p.id = p0.target_program_id AND p.organization_id = p0.organization_id
      LEFT JOIN academic_cohorts c ON c.id = p0.target_cohort_id AND c.organization_id = p0.organization_id
      LEFT JOIN academic_sessions s ON s.id = p0.target_session_id AND s.organization_id = p0.organization_id
      LEFT JOIN users u ON u.id = p0.assigned_counselor_id AND u.organization_id = p0.organization_id
      ORDER BY p0.updated_at DESC, p0.created_at DESC
    `;
    const items = await db.query(sql, [...params, paging.limit, paging.offset]);
    res.json(buildPaginatedResponse(items, total, paging));
  }),
);

admissionsRouter.post(
  '/inquiries',
  requirePermission('leads.manage', 'admissions.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      applicantName: z.string().min(2),
      guardianName: z.string().optional(),
      guardianRelation: z.string().optional(),
      guardianPhone: z.string().optional(),
      guardianEmail: z.string().email().optional().or(z.literal('')),
      phone: z.string().min(6),
      email: z.string().email().optional().or(z.literal('')),
      source: z.enum(['walk_in', 'website', 'referral', 'social', 'campaign']).optional(),
      stage: z.enum(['new', 'contacted', 'counseling_scheduled', 'applied', 'approved', 'lost']).optional(),
      branchId: z.string().optional(),
      targetProgramId: z.string().optional(),
      targetCohortId: z.string().optional(),
      targetSessionId: z.string().optional(),
      academicYear: z.string().optional(),
      semester: z.string().optional(),
      dob: z.string().optional(),
      gender: z.string().optional(),
      bloodGroup: z.string().optional(),
      govIdNumber: z.string().optional(),
      address: z.string().optional(),
      city: z.string().optional(),
      state: z.string().optional(),
      postalCode: z.string().optional(),
      previousInstitution: z.string().optional(),
      previousScore: z.string().optional(),
      assignedCounselorId: z.string().optional(),
      notes: z.string().optional(),
      expectedJoiningDate: z.string().optional(),
      initialFollowupDate: z.string().optional(),
    });
    const data = schema.parse(req.body);
    const id = uuidv4();

    await withTransaction(async (db) => {
      await assertOrgScoped(db, 'branches', data.branchId, req.tenantId!, 'Branch');
      await assertOrgScoped(db, 'academic_sessions', data.targetSessionId, req.tenantId!, 'Academic session');
      await assertOrgScoped(db, 'academic_programs', data.targetProgramId, req.tenantId!, 'Program');
      await assertOrgScoped(db, 'academic_cohorts', data.targetCohortId, req.tenantId!, 'Cohort');
      await assertOrgScoped(db, 'users', data.assignedCounselorId, req.tenantId!, 'Assigned counselor');
      const inquiryNo = await nextSequenceNo(db, 'admission_inquiries', 'inquiry_no', req.tenantId!, 'INQ');
      await db.run(
        `INSERT INTO admission_inquiries (
           id, organization_id, branch_id, target_session_id, target_program_id, target_cohort_id,
           academic_year, semester, inquiry_no, applicant_name, dob, gender, blood_group, gov_id_number,
           guardian_name, guardian_relation, guardian_phone, guardian_email,
           phone, email, address, city, state, postal_code, previous_institution, previous_score,
           source, stage, assigned_counselor_id, notes, expected_joining_date
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19, $20, $21, $22, $23, $24, $25, $26, $27, $28, $29, $30, $31)`,
        [
          id,
          req.tenantId,
          data.branchId || null,
          data.targetSessionId || null,
          data.targetProgramId || null,
          data.targetCohortId || null,
          data.academicYear || null,
          data.semester || null,
          inquiryNo,
          data.applicantName.trim(),
          data.dob || null,
          data.gender || null,
          data.bloodGroup || null,
          data.govIdNumber || null,
          data.guardianName?.trim() || null,
          data.guardianRelation?.trim() || null,
          data.guardianPhone?.trim() || null,
          data.guardianEmail || null,
          data.phone.trim(),
          data.email || null,
          data.address || null,
          data.city || null,
          data.state || null,
          data.postalCode || null,
          data.previousInstitution || null,
          data.previousScore || null,
          data.source || 'walk_in',
          data.stage || 'new',
          data.assignedCounselorId || req.user!.id,
          data.notes || null,
          data.expectedJoiningDate || null,
        ],
      );

      if (data.initialFollowupDate) {
        await db.run(
          `INSERT INTO inquiry_followups (id, organization_id, inquiry_id, counselor_id, channel, summary, next_followup_at)
           VALUES ($1, $2, $3, $4, 'call', 'Initial inquiry logged — follow-up scheduled', $5)`,
          [uuidv4(), req.tenantId, id, req.user!.id, data.initialFollowupDate],
        );
      }
    });

    res.status(201).json({ item: await getDb().queryOne('SELECT * FROM admission_inquiries WHERE id = $1', [id]) });
  }),
);

admissionsRouter.patch(
  '/inquiries/:id',
  requirePermission('leads.manage', 'admissions.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      applicantName: z.string().min(2).optional(),
      guardianName: z.string().optional(),
      guardianRelation: z.string().optional(),
      guardianPhone: z.string().optional(),
      guardianEmail: z.string().email().optional().or(z.literal('')),
      phone: z.string().min(6).optional(),
      email: z.string().email().optional().or(z.literal('')),
      source: z.enum(['walk_in', 'website', 'referral', 'social', 'campaign']).optional(),
      stage: z.enum(['new', 'contacted', 'counseling_scheduled', 'applied', 'approved', 'lost']).optional(),
      notes: z.string().optional(),
      targetProgramId: z.string().optional(),
      targetCohortId: z.string().optional(),
      targetSessionId: z.string().optional(),
      academicYear: z.string().optional(),
      semester: z.string().optional(),
      dob: z.string().optional(),
      gender: z.string().optional(),
      bloodGroup: z.string().optional(),
      govIdNumber: z.string().optional(),
      address: z.string().optional(),
      city: z.string().optional(),
      state: z.string().optional(),
      postalCode: z.string().optional(),
      previousInstitution: z.string().optional(),
      previousScore: z.string().optional(),
      assignedCounselorId: z.string().optional(),
      expectedJoiningDate: z.string().optional(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const existing = await db.queryOne<Record<string, unknown> & { stage: string }>(
      'SELECT * FROM admission_inquiries WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Inquiry not found');
    if (existing.stage === 'enrolled' && data.stage && data.stage !== 'enrolled' as string) {
      throw new AppError('Enrolled inquiry cannot be moved back', 400, 'ALREADY_ENROLLED');
    }
    await assertOrgScoped(db, 'academic_programs', data.targetProgramId, req.tenantId!, 'Program');
    await assertOrgScoped(db, 'academic_cohorts', data.targetCohortId, req.tenantId!, 'Cohort');
    await assertOrgScoped(db, 'academic_sessions', data.targetSessionId, req.tenantId!, 'Academic session');
    await assertOrgScoped(db, 'users', data.assignedCounselorId, req.tenantId!, 'Assigned counselor');

    const nextNullable = (val: string | undefined, col: string) =>
      val === undefined ? ((existing[col] as string | null) ?? null) : val.trim() || null;

    await db.run(
      `UPDATE admission_inquiries SET
         applicant_name = COALESCE($1, applicant_name),
         guardian_name = $2,
         guardian_relation = $3,
         guardian_phone = $4,
         guardian_email = $5,
         phone = COALESCE($6, phone),
         email = $7,
         source = COALESCE($8, source),
         stage = COALESCE($9, stage),
         notes = $10,
         target_program_id = COALESCE($11, target_program_id),
         target_cohort_id = COALESCE($12, target_cohort_id),
         target_session_id = COALESCE($13, target_session_id),
         academic_year = $14,
         semester = $15,
         dob = $16,
         gender = $17,
         blood_group = $18,
         gov_id_number = $19,
         address = $20,
         city = $21,
         state = $22,
         postal_code = $23,
         previous_institution = $24,
         previous_score = $25,
         assigned_counselor_id = COALESCE($26, assigned_counselor_id),
         expected_joining_date = $27,
         updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
       WHERE id = $28 AND organization_id = $29`,
      [
        data.applicantName?.trim() || null,
        nextNullable(data.guardianName, 'guardian_name'),
        nextNullable(data.guardianRelation, 'guardian_relation'),
        nextNullable(data.guardianPhone, 'guardian_phone'),
        nextNullable(data.guardianEmail, 'guardian_email'),
        data.phone?.trim() || null,
        nextNullable(data.email, 'email'),
        data.source ?? null,
        data.stage ?? null,
        nextNullable(data.notes, 'notes'),
        data.targetProgramId ?? null,
        data.targetCohortId ?? null,
        data.targetSessionId ?? null,
        nextNullable(data.academicYear, 'academic_year'),
        nextNullable(data.semester, 'semester'),
        nextNullable(data.dob, 'dob'),
        nextNullable(data.gender, 'gender'),
        nextNullable(data.bloodGroup, 'blood_group'),
        nextNullable(data.govIdNumber, 'gov_id_number'),
        nextNullable(data.address, 'address'),
        nextNullable(data.city, 'city'),
        nextNullable(data.state, 'state'),
        nextNullable(data.postalCode, 'postal_code'),
        nextNullable(data.previousInstitution, 'previous_institution'),
        nextNullable(data.previousScore, 'previous_score'),
        data.assignedCounselorId ?? null,
        nextNullable(data.expectedJoiningDate, 'expected_joining_date'),
        req.params.id,
        req.tenantId,
      ],
    );

    res.json({ item: await db.queryOne('SELECT * FROM admission_inquiries WHERE id = $1', [req.params.id]) });
  }),
);

admissionsRouter.post(
  '/inquiries/:id/promote',
  requirePermission('leads.promote', 'leads.manage', 'admissions.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne<{ id: string; stage: string }>(
      'SELECT id, stage FROM admission_inquiries WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Lead not found');
    if (existing.stage === 'enrolled') {
      throw new AppError('Lead is already enrolled', 400, 'ALREADY_ENROLLED');
    }
    await db.run(
      `UPDATE admission_inquiries
       SET stage = 'applied',
           updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
       WHERE id = $1`,
      [existing.id],
    );
    res.json({ item: await db.queryOne('SELECT * FROM admission_inquiries WHERE id = $1', [existing.id]) });
  }),
);

admissionsRouter.delete(
  '/inquiries/:id',
  requirePermission('leads.manage', 'admissions.manage'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne<{ stage: string }>(
      'SELECT stage FROM admission_inquiries WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Inquiry not found');
    if (existing.stage === 'enrolled') {
      throw new AppError('Cannot delete an already enrolled inquiry', 400, 'ALREADY_ENROLLED');
    }
    await db.run('DELETE FROM admission_inquiries WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    res.json({ deleted: true });
  }),
);

admissionsRouter.get(
  '/inquiries/:id/followups',
  requirePermission('leads.view', 'leads.manage', 'admissions.view', 'admissions.manage'),
  asyncHandler(async (req, res) => {
    const items = await getDb().query(
      `SELECT f.*, u.full_name AS counselor_name
       FROM inquiry_followups f
       LEFT JOIN users u ON u.id = f.counselor_id
       WHERE f.inquiry_id = $1 AND f.organization_id = $2
       ORDER BY f.created_at DESC`,
      [req.params.id, req.tenantId],
    );
    res.json({ items });
  }),
);

admissionsRouter.post(
  '/inquiries/:id/followups',
  requirePermission('leads.manage', 'admissions.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      channel: z.enum(['call', 'visit', 'email', 'whatsapp']).optional(),
      summary: z.string().min(2),
      nextFollowupAt: z.string().optional(),
      moveToStage: z.enum(['new', 'contacted', 'counseling_scheduled', 'applied', 'approved', 'lost']).optional(),
    });
    const data = schema.parse(req.body);

    const item = await withTransaction(async (db) => {
      const inquiry = await db.queryOne<{ id: string; stage: string }>(
        'SELECT id, stage FROM admission_inquiries WHERE id = $1 AND organization_id = $2',
        [req.params.id, req.tenantId],
      );
      if (!inquiry) throw new NotFoundError('Inquiry not found');

      const id = uuidv4();
      await db.run(
        `INSERT INTO inquiry_followups (id, organization_id, inquiry_id, counselor_id, channel, summary, next_followup_at)
         VALUES ($1, $2, $3, $4, $5, $6, $7)`,
        [id, req.tenantId, req.params.id, req.user!.id, data.channel || 'call', data.summary.trim(), data.nextFollowupAt || null],
      );

      const nextStage = data.moveToStage || (inquiry.stage === 'new' ? 'contacted' : null);
      if (nextStage && inquiry.stage !== 'enrolled') {
        await db.run(
          `UPDATE admission_inquiries
           SET stage = $1, updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
           WHERE id = $2`,
          [nextStage, inquiry.id],
        );
      } else {
        await db.run(
          `UPDATE admission_inquiries
           SET updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
           WHERE id = $1`,
          [inquiry.id],
        );
      }

      return db.queryOne('SELECT * FROM inquiry_followups WHERE id = $1', [id]);
    });

    res.status(201).json({ item });
  }),
);

admissionsRouter.post(
  '/inquiries/:id/convert',
  requirePermission('admissions.convert', 'admissions.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      cohortId: z.string().min(1),
      sessionId: z.string().optional(),
      branchId: z.string().optional(),
      admissionDate: z.string().optional(),
      gender: z.string().optional(),
      dob: z.string().optional(),
      rollNo: z.string().optional(),
      address: z.string().optional(),
      city: z.string().optional(),
      state: z.string().optional(),
      postalCode: z.string().optional(),
      feeStructureId: z.string().optional(),
      dueDate: z.string().optional(),
    });
    const data = schema.parse(req.body);

    const result = await withTransaction(async (db) => {
      const inquiry = await db.queryOne<{
        id: string;
        applicant_name: string;
        dob: string | null;
        gender: string | null;
        blood_group: string | null;
        gov_id_number: string | null;
        guardian_name: string | null;
        guardian_relation: string | null;
        guardian_phone: string | null;
        guardian_email: string | null;
        phone: string;
        email: string | null;
        address: string | null;
        city: string | null;
        state: string | null;
        postal_code: string | null;
        previous_institution: string | null;
        previous_score: string | null;
        academic_year: string | null;
        semester: string | null;
        branch_id: string | null;
        target_session_id: string | null;
        target_program_id: string | null;
        stage: string;
      }>('SELECT * FROM admission_inquiries WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
      if (!inquiry) throw new NotFoundError('Inquiry not found');
      if (inquiry.stage === 'enrolled') {
        throw new AppError('Inquiry has already been converted to a student', 400, 'ALREADY_ENROLLED');
      }

      const cohort = await db.queryOne<{ id: string; program_id: string; session_id: string }>(
        'SELECT id, program_id, session_id FROM academic_cohorts WHERE id = $1 AND organization_id = $2',
        [data.cohortId, req.tenantId],
      );
      if (!cohort) throw new NotFoundError('Target section/semester not found');
      await assertOrgScoped(db, 'branches', data.branchId, req.tenantId!, 'Branch');
      await assertOrgScoped(db, 'academic_sessions', data.sessionId, req.tenantId!, 'Academic session');
      await assertOrgScoped(db, 'fee_structures', data.feeStructureId, req.tenantId!, 'Fee structure');

      const nameParts = inquiry.applicant_name.trim().split(/\s+/);
      const firstName = nameParts[0];
      const lastName = nameParts.slice(1).join(' ') || '-';

      const studentId = uuidv4();
      const admissionNo = await nextStudentAdmissionNo(db, req.tenantId!);
      const admissionDate = data.admissionDate || new Date().toISOString().slice(0, 10);

      await db.run(
        `INSERT INTO students (
           id, organization_id, branch_id, session_id, program_id, cohort_id,
           academic_year, semester, admission_no, roll_no, first_name, last_name,
           dob, gender, blood_group, gov_id_number, email, phone,
           address, city, state, postal_code, previous_institution, previous_score,
           admission_date, status
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19, $20, $21, $22, $23, $24, $25, 'active')`,
        [
          studentId,
          req.tenantId,
          data.branchId || inquiry.branch_id || null,
          data.sessionId || inquiry.target_session_id || cohort.session_id,
          cohort.program_id,
          cohort.id,
          inquiry.academic_year || null,
          inquiry.semester || null,
          admissionNo,
          data.rollNo || null,
          firstName,
          lastName,
          data.dob || inquiry.dob || null,
          data.gender || inquiry.gender || null,
          inquiry.blood_group || null,
          inquiry.gov_id_number || null,
          inquiry.email || null,
          inquiry.phone,
          data.address || inquiry.address || null,
          data.city || inquiry.city || null,
          data.state || inquiry.state || null,
          data.postalCode || inquiry.postal_code || null,
          inquiry.previous_institution || null,
          inquiry.previous_score || null,
          admissionDate,
        ],
      );

      if (inquiry.guardian_name) {
        await db.run(
          `INSERT INTO student_guardians (id, organization_id, student_id, full_name, relation, phone, email, is_primary)
           VALUES ($1, $2, $3, $4, $5, $6, $7, 1)`,
          [
            uuidv4(),
            req.tenantId,
            studentId,
            inquiry.guardian_name,
            inquiry.guardian_relation || 'Guardian',
            inquiry.guardian_phone || inquiry.phone,
            inquiry.guardian_email || inquiry.email || null,
          ],
        );
      }

      let generatedInvoice: unknown = null;
      if (data.feeStructureId) {
        const struct = await db.queryOne<{ id: string; name: string; total_amount: number; session_id: string }>(
          'SELECT * FROM fee_structures WHERE id = $1 AND organization_id = $2',
          [data.feeStructureId, req.tenantId],
        );
        if (struct) {
          const invId = uuidv4();
          const invoiceNo = await nextSequenceNo(db, 'fee_invoices', 'invoice_no', req.tenantId!, 'INV');
          const dueDate = data.dueDate || new Date(Date.now() + 14 * 86400000).toISOString().slice(0, 10);
          await db.run(
            `INSERT INTO fee_invoices (
               id, organization_id, student_id, session_id, structure_id, invoice_no,
               title, due_date, total_amount, discount_amount, fine_amount, paid_amount, status, created_by
             ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, 0, 0, 0, 'unpaid', $10)`,
            [invId, req.tenantId, studentId, struct.session_id, struct.id, invoiceNo, struct.name, dueDate, struct.total_amount, req.user!.id],
          );

          const items = await db.query<{ fee_head_id: string; label: string; amount: number }>(
            `SELECT fsi.fee_head_id, fh.name AS label, fsi.amount
             FROM fee_structure_items fsi
             JOIN fee_heads fh ON fh.id = fsi.fee_head_id
             WHERE fsi.structure_id = $1`,
            [struct.id],
          );
          const insItemSql = 'INSERT INTO fee_invoice_items (id, invoice_id, fee_head_id, label, amount) VALUES ($1, $2, $3, $4, $5)';
          for (const it of items) {
            await db.run(insItemSql, [uuidv4(), invId, it.fee_head_id, it.label, it.amount]);
          }
          generatedInvoice = await db.queryOne('SELECT * FROM fee_invoices WHERE id = $1', [invId]);
        }
      }

      await db.run(
        `UPDATE admission_inquiries
         SET stage = 'enrolled', converted_student_id = $1,
             updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
         WHERE id = $2`,
        [studentId, inquiry.id],
      );

      return {
        inquiry: await db.queryOne('SELECT * FROM admission_inquiries WHERE id = $1', [inquiry.id]),
        student: await db.queryOne('SELECT * FROM students WHERE id = $1', [studentId]),
        invoice: generatedInvoice,
      };
    });

    const baseUrl = `${req.protocol}://${req.get('host')}`;
    const stuRow = result.student as {
      id: string;
      first_name: string;
      last_name: string;
      admission_no: string;
      phone: string | null;
      session_id: string | null;
    } | null;
    let calendarWhatsapp: unknown = null;
    if (stuRow) {
      calendarWhatsapp = await triggerAdmissionCalendarWhatsapp({
        organizationId: req.tenantId!,
        studentId: stuRow.id,
        studentName: `${stuRow.first_name} ${stuRow.last_name}`.trim(),
        admissionNo: stuRow.admission_no,
        phone: stuRow.phone,
        sessionId: stuRow.session_id,
        sentBy: req.user!.id,
        baseUrl,
      }).catch(() => null);
    }

    res.status(201).json({ ...result, calendarWhatsapp });
  }),
);
