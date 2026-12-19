import crypto from 'node:crypto';
import bcrypt from 'bcryptjs';
import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { env } from '../config/env.js';
import { resolveEffectiveAccess } from '../config/permissions.js';
import { getDb, withTransaction } from '../db/connection.js';
import { requireAuth, signAuthToken } from '../middleware/auth.js';
import type { UserRole } from '../types/express.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { formatDualBranding, type OrganizationRow } from '../utils/branding.js';
import { AppError, ForbiddenError, UnauthorizedError } from '../utils/errors.js';
import { getUserTeachingScopes } from '../utils/teachingScope.js';
import { isSmtpConfigured, sendPasswordResetOtpEmail } from '../utils/mailer.js';

export const authRouter = Router();

const loginSchema = z
  .object({
    email: z.string().max(254).optional(),
    identifier: z.string().min(2).max(254).optional(),
    orgCode: z.string().max(30).optional(),
    password: z.string().min(4).max(200),
  })
  .refine((v) => Boolean((v.identifier || v.email)?.trim()), {
    message: 'Email or Student ID is required',
  });

async function attachUserProfiles(context: Awaited<ReturnType<typeof buildSessionContext>>) {
  const db = getDb();
  const userId = context.user.id;
  const orgId = context.user.organizationId ?? null;

  const studentProfile =
    context.user.role === 'student'
      ? await db.queryOne(
          orgId
            ? `SELECT s.id, s.admission_no AS admission_number, s.roll_no AS roll_number, s.first_name, s.last_name,
                      s.program_id, s.cohort_id, s.academic_year, s.semester, s.session_id,
                      s.branch_id, p.name AS program_name, c.name AS cohort_name, b.name AS branch_name
               FROM students s
               LEFT JOIN academic_programs p ON p.id = s.program_id
               LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
               LEFT JOIN branches b ON b.id = s.branch_id
               WHERE s.user_id = $1 AND s.organization_id = $2
               LIMIT 1`
            : `SELECT s.id, s.admission_no AS admission_number, s.roll_no AS roll_number, s.first_name, s.last_name,
                      s.program_id, s.cohort_id, s.academic_year, s.semester, s.session_id,
                      s.branch_id, p.name AS program_name, c.name AS cohort_name, b.name AS branch_name
               FROM students s
               LEFT JOIN academic_programs p ON p.id = s.program_id
               LEFT JOIN academic_cohorts c ON c.id = s.cohort_id
               LEFT JOIN branches b ON b.id = s.branch_id
               WHERE s.user_id = $1
               LIMIT 1`,
          orgId ? [userId, orgId] : [userId],
        )
      : null;

  const employeeProfile = orgId
    ? await db.queryOne(
        `SELECT e.id, e.employee_code, e.first_name, e.last_name, e.designation, e.department,
                e.branch_id, e.geofence_exempt, b.name AS branch_name,
                b.latitude AS branch_lat, b.longitude AS branch_lng,
                b.geofence_radius_meters, b.geofence_enabled
         FROM employees e
         LEFT JOIN branches b ON b.id = e.branch_id
         WHERE e.user_id = $1 AND e.organization_id = $2
         LIMIT 1`,
        [userId, orgId],
      )
    : null;

  const scopeCtx = orgId
    ? await getUserTeachingScopes(db, orgId, userId, context.user.role)
    : { isScoped: false, scopes: [] };

  return {
    ...context,
    studentProfile: studentProfile ?? null,
    employeeProfile: employeeProfile ?? null,
    isClassScoped: scopeCtx.isScoped,
    teachingScopes: scopeCtx.scopes,
  };
}

async function buildSessionContext(userId: string, preferredOrgId?: string) {
  const db = getDb();
  const user = (await db.queryOne<{
    id: string;
    organization_id: string | null;
    branch_id: string | null;
    email: string;
    full_name: string;
    role: UserRole;
    modules_json: string | null;
    permissions_json: string | null;
    phone: string | null;
    is_active: number;
    must_change_password: number;
  }>(
    `SELECT id, organization_id, branch_id, email, full_name, role, modules_json, permissions_json, phone, is_active, must_change_password
     FROM users WHERE id = $1`,
    [userId],
  ))!;
  const access = resolveEffectiveAccess(user.role, user.modules_json, user.permissions_json);

  let organizations: OrganizationRow[] = [];
  if (user.role === 'super_admin') {
    organizations = await db.query<OrganizationRow>('SELECT * FROM organizations ORDER BY name ASC');
  } else if (user.organization_id) {
    const org = await db.queryOne<OrganizationRow>('SELECT * FROM organizations WHERE id = $1', [user.organization_id]);
    if (!org || org.status !== 'active') {
      throw new ForbiddenError('Organization account is suspended. Contact platform support.');
    }
    organizations = [org];
  }

  const activeOrg =
    (preferredOrgId ? organizations.find((o) => o.id === preferredOrgId) : undefined) ||
    organizations.find((o) => o.id === user.organization_id) ||
    organizations[0] ||
    null;

  const branches = activeOrg
    ? await db.query('SELECT * FROM branches WHERE organization_id = $1 ORDER BY is_main DESC, name ASC', [
        activeOrg.id,
      ])
    : [];

  const sessions = activeOrg
    ? await db.query('SELECT * FROM academic_sessions WHERE organization_id = $1 ORDER BY is_active DESC, start_date DESC', [
        activeOrg.id,
      ])
    : [];

  return {
    user: {
      id: user.id,
      organizationId: user.organization_id,
      branchId: user.branch_id,
      email: user.email,
      fullName: user.full_name,
      role: user.role,
      modules: access.modules,
      permissions: access.permissions,
      phone: user.phone,
      mustChangePassword: Number(user.must_change_password) === 1,
    },
    activeOrganization: activeOrg ? formatDualBranding(activeOrg).tenant : null,
    branding: formatDualBranding(activeOrg),
    organizations: organizations.map((o) => formatDualBranding(o).tenant),
    branches,
    sessions,
  };
}

authRouter.post(
  '/login',
  asyncHandler(async (req, res) => {
    const { email, identifier, orgCode, password } = loginSchema.parse(req.body);
    const rawIdentifier = (identifier || email || '').trim();
    const db = getDb();
    type LoginUserRow = {
      id: string;
      organization_id: string | null;
      role: UserRole;
      password_hash: string;
      is_active: number;
      token_version: number;
    };
    let user: LoginUserRow | null = null;
    if (rawIdentifier.includes('@')) {
      user =
        (await db.queryOne<LoginUserRow>(
          'SELECT id, organization_id, role, password_hash, is_active, token_version FROM users WHERE LOWER(email) = LOWER($1)',
          [rawIdentifier],
        )) ?? null;
    } else {
      const trimmedOrg = orgCode?.trim();
      const matches = await db.query<LoginUserRow>(
        trimmedOrg
          ? `SELECT u.id, u.organization_id, u.role, u.password_hash, u.is_active, u.token_version
             FROM users u
             LEFT JOIN organizations o ON o.id = u.organization_id
             WHERE (
               LOWER(u.login_id) = LOWER($1)
               OR LOWER(u.email) = LOWER($1)
               OR EXISTS (SELECT 1 FROM students s WHERE s.user_id = u.id AND LOWER(s.admission_no) = LOWER($1))
             )
               AND (LOWER(o.code) = LOWER($2) OR LOWER(o.name) = LOWER($2))
             LIMIT 2`
          : `SELECT u.id, u.organization_id, u.role, u.password_hash, u.is_active, u.token_version
             FROM users u
             WHERE LOWER(u.login_id) = LOWER($1)
                OR LOWER(u.email) = LOWER($1)
                OR EXISTS (SELECT 1 FROM students s WHERE s.user_id = u.id AND LOWER(s.admission_no) = LOWER($1))
             LIMIT 2`,
        trimmedOrg ? [rawIdentifier, trimmedOrg] : [rawIdentifier],
      );
      if (matches.length > 1) {
        throw new AppError(
          'Multiple institutions match this Student ID. Enter your School Code too.',
          400,
          'ORG_CODE_REQUIRED',
        );
      }
      user = matches[0] ?? null;
    }

    if (!user || user.is_active !== 1 || !(await bcrypt.compare(password, user.password_hash))) {
      throw new UnauthorizedError('Invalid email or password');
    }

    if (user.role !== 'super_admin' && user.organization_id) {
      const orgRow = await db.queryOne<{ status: string }>('SELECT status FROM organizations WHERE id = $1', [
        user.organization_id,
      ]);
      if (!orgRow || orgRow.status !== 'active') {
        throw new UnauthorizedError('Organization account is suspended. Contact platform support.');
      }
    }

    const token = signAuthToken({
      id: user.id,
      role: user.role,
      organizationId: user.organization_id,
      tokenVersion: user.token_version,
    });

    const context = await attachUserProfiles(await buildSessionContext(user.id));
    res.json({ token, ...context });
  }),
);

authRouter.get(
  '/me',
  requireAuth,
  asyncHandler(async (req, res) => {
    const preferredOrgId = typeof req.headers['x-organization-id'] === 'string'
      ? req.headers['x-organization-id'].trim()
      : undefined;
    res.json(await attachUserProfiles(await buildSessionContext(req.user!.id, preferredOrgId)));
  }),
);

authRouter.post(
  '/change-password',
  requireAuth,
  asyncHandler(async (req, res) => {
    const schema = z.object({
      currentPassword: z.string().min(4).max(200),
      newPassword: z.string().min(6).max(200),
    });
    const { currentPassword, newPassword } = schema.parse(req.body);
    const db = getDb();
    const row = await db.queryOne<{
      id: string;
      role: UserRole;
      organization_id: string | null;
      password_hash: string;
      token_version: number;
    }>('SELECT id, role, organization_id, password_hash, token_version FROM users WHERE id = $1', [req.user!.id]);
    if (!row) {
      throw new UnauthorizedError('Account not found');
    }

    if (!(await bcrypt.compare(currentPassword, row.password_hash))) {
      throw new AppError('Current password is incorrect', 400, 'INVALID_PASSWORD');
    }

    const hash = await bcrypt.hash(newPassword, 10);
    const nextTv = (row.token_version ?? 1) + 1;
    await db.run('UPDATE users SET password_hash = $1, token_version = $2, must_change_password = 0 WHERE id = $3', [
      hash,
      nextTv,
      req.user!.id,
    ]);

    const token = signAuthToken({
      id: row.id,
      role: row.role,
      organizationId: row.organization_id,
      tokenVersion: nextTv,
    });
    res.json({ message: 'Password updated successfully', token });
  }),
);

const OTP_RESEND_COOLDOWN_SECONDS = 150;
const OTP_RESEND_COOLDOWN_MS = OTP_RESEND_COOLDOWN_SECONDS * 1000;
const otpResendTimestamps = new Map<string, number>();

export function clearOtpResendCooldownsForTesting(): void {
  otpResendTimestamps.clear();
}

function hashOtp(userId: string, otp: string): string {
  return crypto.createHmac('sha256', env.jwtSecret).update(`${userId}:${otp}`).digest('hex');
}

authRouter.post(
  '/forgot-password',
  asyncHandler(async (req, res) => {
    const schema = z.object({
      email: z.string().email().max(254),
    });
    const { email } = schema.parse(req.body);
    if (!isSmtpConfigured()) {
      throw new AppError(
        'Email SMTP is not configured on the server. Configure SMTP_HOST, SMTP_USER, and SMTP_PASS.',
        503,
        'SMTP_NOT_CONFIGURED',
      );
    }

    const db = getDb();
    const normalizedEmail = email.trim().toLowerCase();
    const now = Date.now();
    let lastSentAt = otpResendTimestamps.get(normalizedEmail);
    if (lastSentAt === undefined && process.env.NODE_ENV !== 'test') {
      const recentOtp = await db.queryOne<{ created_at: string }>(
        `SELECT created_at FROM password_reset_otps
         WHERE LOWER(email) = LOWER($1)
         ORDER BY created_at DESC LIMIT 1`,
        [normalizedEmail],
      );
      if (recentOtp?.created_at) {
        const parsed = Date.parse(recentOtp.created_at);
        if (Number.isFinite(parsed)) {
          lastSentAt = parsed;
        }
      }
    }
    if (lastSentAt !== undefined && now - lastSentAt < OTP_RESEND_COOLDOWN_MS) {
      const retryAfterSeconds = Math.ceil((OTP_RESEND_COOLDOWN_MS - (now - lastSentAt)) / 1000);
      res.setHeader('Retry-After', String(retryAfterSeconds));
      throw new AppError(
        `Please wait ${retryAfterSeconds}s before requesting another OTP.`,
        429,
        'OTP_RESEND_COOLDOWN',
      );
    }

    const user = await db.queryOne<{
      id: string;
      organization_id: string | null;
      full_name: string;
      role: UserRole;
      is_active: number;
    }>('SELECT id, organization_id, full_name, role, is_active FROM users WHERE LOWER(email) = LOWER($1)', [
      normalizedEmail,
    ]);

    if (user && user.is_active === 1) {
      let orgAllowed = true;
      let brandName: string | undefined;
      if (user.organization_id) {
        const orgRow = await db.queryOne<{ status: string; crm_title: string }>(
          'SELECT status, crm_title FROM organizations WHERE id = $1',
          [user.organization_id],
        );
        if (!orgRow || orgRow.status !== 'active') {
          orgAllowed = user.role === 'super_admin';
        } else {
          brandName = orgRow.crm_title;
        }
      }

      if (orgAllowed) {
        const otp = crypto.randomInt(100000, 1000000).toString();
        const otpHash = hashOtp(user.id, otp);
        const otpId = uuidv4();
        const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString();

        await withTransaction(async (tx) => {
          await tx.run(
            `UPDATE password_reset_otps
             SET used_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
             WHERE user_id = $1 AND used_at IS NULL`,
            [user.id],
          );
          await tx.run(
            `INSERT INTO password_reset_otps (id, user_id, email, otp_hash, attempts, expires_at)
             VALUES ($1, $2, $3, $4, 0, $5)`,
            [otpId, user.id, normalizedEmail, otpHash, expiresAt],
          );
        });

        await sendPasswordResetOtpEmail({
          to: normalizedEmail,
          fullName: user.full_name,
          otp,
          brandName,
        });
      }
    }

    otpResendTimestamps.set(normalizedEmail, Date.now());
    if (otpResendTimestamps.size > 1000) {
      const cutoff = Date.now() - OTP_RESEND_COOLDOWN_MS;
      for (const [k, ts] of otpResendTimestamps.entries()) {
        if (ts < cutoff) otpResendTimestamps.delete(k);
      }
    }

    res.json({
      message: 'If an active account exists for this email, a 6-digit OTP has been sent.',
      resendCooldownSeconds: OTP_RESEND_COOLDOWN_SECONDS,
    });
  }),
);

authRouter.post(
  '/reset-password-otp',
  asyncHandler(async (req, res) => {
    const schema = z.object({
      email: z.string().email().max(254),
      otp: z.string().regex(/^\d{6}$/, 'OTP must be a 6-digit number'),
      newPassword: z.string().min(6).max(200),
    });
    const { email, otp, newPassword } = schema.parse(req.body);
    const db = getDb();
    const normalizedEmail = email.trim().toLowerCase();

    const user = await db.queryOne<{
      id: string;
      organization_id: string | null;
      role: UserRole;
      is_active: number;
    }>('SELECT id, organization_id, role, is_active FROM users WHERE LOWER(email) = LOWER($1)', [normalizedEmail]);

    if (!user || user.is_active !== 1) {
      throw new AppError('Invalid or expired 6-digit OTP', 400, 'INVALID_OTP');
    }

    const otpRow = await db.queryOne<{ id: string; otp_hash: string; attempts: number; expires_at: string }>(
      `SELECT id, otp_hash, attempts, expires_at
       FROM password_reset_otps
       WHERE user_id = $1 AND used_at IS NULL
       ORDER BY created_at DESC
       LIMIT 1`,
      [user.id],
    );

    const nowIso = new Date().toISOString();
    if (!otpRow || otpRow.attempts >= 5 || otpRow.expires_at <= nowIso) {
      throw new AppError('Invalid or expired 6-digit OTP. Please request a new code.', 400, 'INVALID_OTP');
    }

    const expectedHash = hashOtp(user.id, otp.trim());
    const storedBuf = Buffer.from(otpRow.otp_hash, 'hex');
    const expectedBuf = Buffer.from(expectedHash, 'hex');
    const matched = storedBuf.length === expectedBuf.length && crypto.timingSafeEqual(storedBuf, expectedBuf);

    if (!matched) {
      await db.run('UPDATE password_reset_otps SET attempts = attempts + 1 WHERE id = $1', [otpRow.id]);
      throw new AppError('Invalid or expired 6-digit OTP', 400, 'INVALID_OTP');
    }

    const nextHash = await bcrypt.hash(newPassword, 10);
    await withTransaction(async (tx) => {
      await tx.run('UPDATE users SET password_hash = $1, token_version = token_version + 1 WHERE id = $2', [
        nextHash,
        user.id,
      ]);
      await tx.run(
        `UPDATE password_reset_otps
         SET used_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
         WHERE user_id = $1 AND used_at IS NULL`,
        [user.id],
      );
    });

    res.json({ message: 'Password reset successfully. Please sign in with your new password.' });
  }),
);
