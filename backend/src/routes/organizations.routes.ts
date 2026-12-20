import path from 'node:path';
import bcrypt from 'bcryptjs';
import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import {
  ALL_MODULE_IDS,
  ALL_PERMISSION_IDS,
  ASSIGNABLE_ROLE_PRESETS,
  EDU_MODULES,
  EDU_PERMISSIONS,
  ROLE_PRESETS,
  isAdminRole,
  resolveEffectiveAccess,
  sanitizeModulesAndPermissions,
} from '../config/permissions.js';
import { getDb, withTransaction } from '../db/connection.js';
import { requireAuth, signAuthToken } from '../middleware/auth.js';
import { requirePermission, requireRoles } from '../middleware/rbac.js';
import type { AuthUser, UserRole } from '../types/express.js';
import { requireTenant } from '../middleware/tenant.js';
import { uploadLogoMiddleware } from '../middleware/upload.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { formatDualBranding, type OrganizationRow } from '../utils/branding.js';
import { AppError, ForbiddenError, NotFoundError } from '../utils/errors.js';
import { buildPaginatedResponse, parsePagination } from '../utils/pagination.js';
import { assertOrgScoped, matchesMagicBytes, nextSequenceNo, unlinkSafe } from '../utils/validation.js';
import { maskSecret, sendOrgWhatsappMessage } from '../utils/whatsapp.js';

export const organizationsRouter = Router();
organizationsRouter.use(requireAuth);

const createOrgSchema = z.object({
  name: z.string().min(2),
  code: z.string().min(2).max(20),
  crmTitle: z.string().min(2),
  studentAppName: z.string().max(80).optional(),
  shortName: z.string().optional(),
  institutionType: z.enum(['school', 'college', 'both']),
  affiliationBoard: z.string().optional(),
  customDomain: z.string().optional(),
  primaryColor: z.string().regex(/^#[0-9A-Fa-f]{6}$/).optional(),
  accentColor: z.string().regex(/^#[0-9A-Fa-f]{6}$/).optional(),
  receiptFooter: z.string().optional(),
  showVendorBranding: z.boolean().optional(),
  email: z.string().email().optional().or(z.literal('')),
  phone: z.string().optional(),
  address: z.string().optional(),
  website: z.string().optional(),
  adminName: z.string().min(2).optional(),
  adminEmail: z.string().email().optional(),
  adminPassword: z.string().min(6).max(200).optional(),
});

organizationsRouter.get(
  '/',
  requireRoles('super_admin'),
  asyncHandler(async (_req, res) => {
    const db = getDb();
    const rows = await db.query<OrganizationRow>('SELECT * FROM organizations ORDER BY created_at DESC');
    res.json({ items: rows.map((r) => formatDualBranding(r).tenant) });
  }),
);

organizationsRouter.post(
  '/',
  requireRoles('super_admin'),
  asyncHandler(async (req, res) => {
    const data = createOrgSchema.parse(req.body);
    if ((data.adminEmail && !data.adminPassword) || (!data.adminEmail && data.adminPassword)) {
      throw new AppError(
        'Both adminEmail and adminPassword are required when creating an initial org admin',
        400,
        'INVALID_ADMIN_FIELDS',
      );
    }
    const orgId = uuidv4();
    const branchId = uuidv4();
    const sessionId = uuidv4();
    const adminPasswordHash =
      data.adminEmail && data.adminPassword ? await bcrypt.hash(data.adminPassword, 10) : null;

    await withTransaction(async (db) => {
      await db.run(
        `INSERT INTO organizations (
           id, name, code, crm_title, student_app_name, short_name, institution_type, affiliation_board,
           custom_domain, primary_color, accent_color, receipt_footer, show_vendor_branding,
           email, phone, address, website, status
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, 'active')`,
        [
          orgId,
          data.name.trim(),
          data.code.trim().toUpperCase(),
          data.crmTitle.trim(),
          data.studentAppName?.trim() || null,
          data.shortName?.trim() || data.code.trim().toUpperCase(),
          data.institutionType,
          data.affiliationBoard || null,
          data.customDomain?.trim() || null,
          data.primaryColor || '#15803D',
          data.accentColor || '#22C55E',
          data.receiptFooter || null,
          data.showVendorBranding === false ? 0 : 1,
          data.email || null,
          data.phone || null,
          data.address || null,
          data.website || null,
        ],
      );

      await db.run(
        `INSERT INTO branches (id, organization_id, name, code, is_main, address, phone, email)
         VALUES ($1, $2, 'Main Campus', $3, 1, $4, $5, $6)`,
        [branchId, orgId, `${data.code.trim().toUpperCase()}-MAIN`, data.address || null, data.phone || null, data.email || null],
      );

      const year = new Date().getFullYear();
      await db.run(
        `INSERT INTO academic_sessions (id, organization_id, name, start_date, end_date, is_active)
         VALUES ($1, $2, $3, $4, $5, 1)`,
        [sessionId, orgId, `${year}-${year + 1}`, `${year}-04-01`, `${year + 1}-03-31`],
      );

      if (data.adminEmail && adminPasswordHash) {
        await db.run(
          `INSERT INTO users (id, organization_id, branch_id, email, password_hash, full_name, role)
           VALUES ($1, $2, $3, $4, $5, $6, 'org_admin')`,
          [
            uuidv4(),
            orgId,
            branchId,
            data.adminEmail.trim().toLowerCase(),
            adminPasswordHash,
            data.adminName || `${data.code.toUpperCase()} Admin`,
          ],
        );
      }
    });

    const created = (await getDb().queryOne<OrganizationRow>('SELECT * FROM organizations WHERE id = $1', [orgId]))!;
    res.status(201).json({ item: formatDualBranding(created).tenant });
  }),
);

organizationsRouter.patch(
  '/:id',
  requireRoles('super_admin'),
  asyncHandler(async (req, res) => {
    const targetId = req.params.id;
    if (req.user!.role !== 'super_admin' && req.user!.organizationId !== targetId) {
      throw new ForbiddenError('Cannot update another organization');
    }

    const patchSchema = createOrgSchema.partial().extend({
      status: z.enum(['active', 'suspended']).optional(),
    });
    const data = patchSchema.parse(req.body);
    const db = getDb();
    const existing = await db.queryOne<OrganizationRow>('SELECT * FROM organizations WHERE id = $1', [targetId]);
    if (!existing) throw new NotFoundError('Organization not found');

    const nextNullable = (val: string | undefined, prev: string | null) =>
      val === undefined ? prev : val.trim() || null;

    await db.run(
      `UPDATE organizations SET
         name = COALESCE($1, name),
         crm_title = COALESCE($2, crm_title),
         student_app_name = $3,
         short_name = $4,
         institution_type = COALESCE($5, institution_type),
         affiliation_board = $6,
         custom_domain = $7,
         primary_color = COALESCE($8, primary_color),
         accent_color = COALESCE($9, accent_color),
         receipt_footer = $10,
         show_vendor_branding = COALESCE($11, show_vendor_branding),
         email = $12,
         phone = $13,
         address = $14,
         website = $15,
         status = COALESCE($16, status)
       WHERE id = $17`,
      [
        data.name?.trim() ?? null,
        data.crmTitle?.trim() ?? null,
        nextNullable(data.studentAppName, existing.student_app_name ?? null),
        nextNullable(data.shortName, existing.short_name),
        data.institutionType ?? null,
        nextNullable(data.affiliationBoard, existing.affiliation_board),
        nextNullable(data.customDomain, existing.custom_domain),
        data.primaryColor ?? null,
        data.accentColor ?? null,
        nextNullable(data.receiptFooter, existing.receipt_footer),
        data.showVendorBranding === undefined ? null : data.showVendorBranding ? 1 : 0,
        nextNullable(data.email, existing.email),
        nextNullable(data.phone, existing.phone),
        nextNullable(data.address, existing.address),
        nextNullable(data.website, existing.website),
        data.status ?? null,
        targetId,
      ],
    );

    const updated = (await db.queryOne<OrganizationRow>('SELECT * FROM organizations WHERE id = $1', [targetId]))!;
    res.json({ item: formatDualBranding(updated).tenant });
  }),
);

organizationsRouter.delete(
  '/:id',
  requireRoles('super_admin'),
  asyncHandler(async (req, res) => {
    const targetId = req.params.id;
    const db = getDb();
    const existing = await db.queryOne<{
      id: string;
      code: string;
      name: string;
      logo_path: string | null;
      student_app_logo_path: string | null;
    }>(
      'SELECT id, code, name, logo_path, student_app_logo_path FROM organizations WHERE id = $1',
      [targetId],
    );
    if (!existing) throw new NotFoundError('Organization not found');

    const docPaths = (
      await db.query<{ stored_path: string }>('SELECT stored_path FROM documents WHERE organization_id = $1', [targetId])
    ).map((d) => d.stored_path);

    await withTransaction(async (tx) => {
      // Preserve super_admin accounts if any were associated with this tenant
      await tx.run("UPDATE users SET organization_id = NULL WHERE role = 'super_admin' AND organization_id = $1", [
        targetId,
      ]);
      await tx.run('DELETE FROM organizations WHERE id = $1', [targetId]);
    });

    for (const filePath of [...docPaths, existing.logo_path, existing.student_app_logo_path]) {
      unlinkSafe(filePath);
    }

    res.json({ message: 'Organization account permanently deleted', deletedId: targetId });
  }),
);

organizationsRouter.post(
  '/logo',
  requireTenant,
  requireRoles('super_admin'),
  uploadLogoMiddleware.single('file'),
  asyncHandler(async (req, res) => {
    if (!req.file) throw new AppError('Logo image file is required', 400, 'FILE_REQUIRED');
    const ext = path.extname(req.file.originalname).toLowerCase();
    if (!matchesMagicBytes(req.file.path, ext)) {
      unlinkSafe(req.file.path);
      throw new AppError('Logo image contents do not match its declared extension', 400, 'INVALID_FILE_SIGNATURE');
    }
    const db = getDb();
    const prev = await db.queryOne<{ logo_path: string | null }>('SELECT logo_path FROM organizations WHERE id = $1', [
      req.tenantId,
    ]);
    await db.run('UPDATE organizations SET logo_path = $1 WHERE id = $2', [req.file.path, req.tenantId]);
    if (prev?.logo_path && prev.logo_path !== req.file.path) {
      unlinkSafe(prev.logo_path);
    }
    const updated = (await db.queryOne<OrganizationRow>('SELECT * FROM organizations WHERE id = $1', [req.tenantId]))!;
    res.json({ item: formatDualBranding(updated).tenant });
  }),
);

organizationsRouter.post(
  '/student-logo',
  requireTenant,
  requireRoles('super_admin'),
  uploadLogoMiddleware.single('file'),
  asyncHandler(async (req, res) => {
    if (!req.file) throw new AppError('Student app logo image file is required', 400, 'FILE_REQUIRED');
    const ext = path.extname(req.file.originalname).toLowerCase();
    if (!matchesMagicBytes(req.file.path, ext)) {
      unlinkSafe(req.file.path);
      throw new AppError('Logo image contents do not match its declared extension', 400, 'INVALID_FILE_SIGNATURE');
    }
    const db = getDb();
    const prev = await db.queryOne<{ student_app_logo_path: string | null }>(
      'SELECT student_app_logo_path FROM organizations WHERE id = $1',
      [req.tenantId],
    );
    await db.run('UPDATE organizations SET student_app_logo_path = $1 WHERE id = $2', [req.file.path, req.tenantId]);
    if (prev?.student_app_logo_path && prev.student_app_logo_path !== req.file.path) {
      unlinkSafe(prev.student_app_logo_path);
    }
    const updated = (await db.queryOne<OrganizationRow>('SELECT * FROM organizations WHERE id = $1', [req.tenantId]))!;
    res.json({ item: formatDualBranding(updated).tenant });
  }),
);

organizationsRouter.delete(
  '/student-logo',
  requireTenant,
  requireRoles('super_admin'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const prev = await db.queryOne<{ student_app_logo_path: string | null }>(
      'SELECT student_app_logo_path FROM organizations WHERE id = $1',
      [req.tenantId],
    );
    await db.run('UPDATE organizations SET student_app_logo_path = NULL WHERE id = $1', [req.tenantId]);
    if (prev?.student_app_logo_path) {
      unlinkSafe(prev.student_app_logo_path);
    }
    const updated = (await db.queryOne<OrganizationRow>('SELECT * FROM organizations WHERE id = $1', [req.tenantId]))!;
    res.json({ item: formatDualBranding(updated).tenant });
  }),
);

// Branches
organizationsRouter.get(
  '/branches',
  requireTenant,
  asyncHandler(async (req, res) => {
    const items = await getDb().query('SELECT * FROM branches WHERE organization_id = $1 ORDER BY is_main DESC, name ASC', [
      req.tenantId,
    ]);
    res.json({ items });
  }),
);

organizationsRouter.post(
  '/branches',
  requireTenant,
  requireRoles('super_admin'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      name: z.string().min(2),
      code: z.string().min(2),
      isMain: z.boolean().optional(),
      phone: z.string().optional(),
      email: z.string().email().optional().or(z.literal('')),
      address: z.string().optional(),
    });
    const data = schema.parse(req.body);
    const id = uuidv4();
    await withTransaction(async (db) => {
      if (data.isMain) {
        await db.run('UPDATE branches SET is_main = 0 WHERE organization_id = $1', [req.tenantId]);
      }
      await db.run(
        `INSERT INTO branches (id, organization_id, name, code, is_main, phone, email, address)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
        [
          id,
          req.tenantId,
          data.name.trim(),
          data.code.trim().toUpperCase(),
          data.isMain ? 1 : 0,
          data.phone || null,
          data.email || null,
          data.address || null,
        ],
      );
    });
    const item = await getDb().queryOne('SELECT * FROM branches WHERE id = $1', [id]);
    res.status(201).json({ item });
  }),
);

organizationsRouter.delete(
  '/branches/:id',
  requireTenant,
  requireRoles('super_admin'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne<{ id: string; is_main: number }>(
      'SELECT id, is_main FROM branches WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Branch not found');
    const total = (await db.queryOne<{ cnt: number }>('SELECT COUNT(*)::int AS cnt FROM branches WHERE organization_id = $1', [req.tenantId]))?.cnt ?? 0;
    if (total <= 1) {
      throw new AppError('Cannot delete the last remaining branch', 400, 'CANNOT_DELETE_LAST_BRANCH');
    }
    await db.run('DELETE FROM branches WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    res.json({ deleted: true });
  }),
);

organizationsRouter.patch(
  '/branches/:id/geofence',
  requireTenant,
  requireRoles('super_admin', 'org_admin'),
  asyncHandler(async (req, res) => {
    const hhmm = z.string().regex(/^\d{2}:\d{2}$/).nullable().optional();
    const schema = z.object({
      latitude: z.number().min(-90).max(90).nullable(),
      longitude: z.number().min(-180).max(180).nullable(),
      geofenceRadiusMeters: z.number().int().min(20).max(10000).default(150),
      geofenceEnabled: z.boolean().default(true),
      timeWindowEnabled: z.boolean().optional(),
      operatingStart: hhmm,
      operatingEnd: hhmm,
      attendancePolicyMode: z.enum(['balanced', 'strict']).optional(),
      checkInEarlyMinutes: z.number().int().min(0).max(120).optional(),
      lateGraceMinutes: z.number().int().min(0).max(60).optional(),
      lateCutoffTime: hhmm,
      checkInStart: hhmm,
      checkInEnd: hhmm,
      checkOutStart: hhmm,
      checkOutEnd: hhmm,
      halfDayEnabled: z.boolean().optional(),
      halfDayCheckInStart: hhmm,
      halfDayCheckInEnd: hhmm,
      halfDayCheckOutStart: hhmm,
      halfDayCheckOutEnd: hhmm,
    });
    const data = schema.parse(req.body);
    if (data.geofenceEnabled && (data.latitude === null || data.longitude === null)) {
      throw new AppError('Latitude and longitude are required when enabling geofencing', 400, 'COORDS_REQUIRED');
    }
    if (data.timeWindowEnabled) {
      if (data.operatingStart && data.operatingEnd && data.operatingStart >= data.operatingEnd) {
        throw new AppError('Organization start time must be before end time.', 400, 'INVALID_TIME_WINDOW');
      }
      if (!data.operatingStart && (!data.checkInStart || !data.checkInEnd)) {
        throw new AppError('Set organization operating start & end times.', 400, 'TIME_WINDOW_REQUIRED');
      }
    }
    const db = getDb();
    const existing = await db.queryOne('SELECT id FROM branches WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (!existing) throw new NotFoundError('Branch not found');
    await db.run(
      `UPDATE branches SET
         latitude = $1,
         longitude = $2,
         geofence_radius_meters = $3,
         geofence_enabled = $4,
         time_window_enabled = COALESCE($5, time_window_enabled),
         operating_start = COALESCE($6, operating_start),
         operating_end = COALESCE($7, operating_end),
         attendance_policy_mode = COALESCE($8, attendance_policy_mode),
         check_in_early_minutes = COALESCE($9, check_in_early_minutes),
         late_grace_minutes = COALESCE($10, late_grace_minutes),
         late_cutoff_time = $11,
         check_in_start = $12,
         check_in_end = $13,
         check_out_start = $14,
         check_out_end = $15,
         half_day_enabled = COALESCE($16, half_day_enabled),
         half_day_check_in_start = $17,
         half_day_check_in_end = $18,
         half_day_check_out_start = $19,
         half_day_check_out_end = $20
       WHERE id = $21 AND organization_id = $22`,
      [
        data.latitude,
        data.longitude,
        data.geofenceRadiusMeters,
        data.geofenceEnabled ? 1 : 0,
        data.timeWindowEnabled === undefined ? null : data.timeWindowEnabled ? 1 : 0,
        data.operatingStart ?? null,
        data.operatingEnd ?? null,
        data.attendancePolicyMode ?? null,
        data.checkInEarlyMinutes ?? null,
        data.lateGraceMinutes ?? null,
        data.lateCutoffTime ?? null,
        data.checkInStart ?? null,
        data.checkInEnd ?? null,
        data.checkOutStart ?? null,
        data.checkOutEnd ?? null,
        data.halfDayEnabled === undefined ? null : data.halfDayEnabled ? 1 : 0,
        data.halfDayCheckInStart ?? null,
        data.halfDayCheckInEnd ?? null,
        data.halfDayCheckOutStart ?? null,
        data.halfDayCheckOutEnd ?? null,
        req.params.id,
        req.tenantId,
      ],
    );
    const item = await db.queryOne('SELECT * FROM branches WHERE id = $1', [req.params.id]);
    res.json({ item });
  }),
);

organizationsRouter.get(
  '/integrations',
  requireTenant,
  requireRoles('super_admin', 'org_admin'),
  asyncHandler(async (req, res) => {
    const row = await getDb().queryOne<{
      id: string;
      public_portal_enabled: number;
      upi_id: string | null;
      upi_payee_name: string | null;
      payment_gateway_provider: string;
      payment_gateway_key: string | null;
      payment_gateway_secret: string | null;
      payment_webhook_secret: string | null;
      whatsapp_provider: string;
      whatsapp_api_url: string | null;
      whatsapp_api_token: string | null;
      whatsapp_phone_number_id: string | null;
      whatsapp_sender_number: string | null;
      whatsapp_enabled: number;
      whatsapp_notify_absent: number;
      whatsapp_notify_fee_due: number;
      whatsapp_notify_admission: number;
    }>(
      `SELECT id, public_portal_enabled, upi_id, upi_payee_name, payment_gateway_provider,
              payment_gateway_key, payment_gateway_secret, payment_webhook_secret,
              whatsapp_provider, whatsapp_api_url, whatsapp_api_token,
              whatsapp_phone_number_id, whatsapp_sender_number, whatsapp_enabled,
              whatsapp_notify_absent, whatsapp_notify_fee_due, whatsapp_notify_admission
       FROM organizations WHERE id = $1`,
      [req.tenantId],
    );
    if (!row) throw new NotFoundError('Organization not found');
    res.json({
      whatsapp: {
        provider: row.whatsapp_provider || 'none',
        apiUrl: row.whatsapp_api_url,
        apiTokenMasked: maskSecret(row.whatsapp_api_token),
        hasApiToken: Boolean(row.whatsapp_api_token),
        phoneNumberId: row.whatsapp_phone_number_id,
        senderNumber: row.whatsapp_sender_number,
        enabled: Number(row.whatsapp_enabled) === 1,
        notifyAbsent: Number(row.whatsapp_notify_absent) === 1,
        notifyFeeDue: Number(row.whatsapp_notify_fee_due) === 1,
        notifyAdmission: Number(row.whatsapp_notify_admission) === 1,
      },
      payment: {
        publicPortalEnabled: Number(row.public_portal_enabled ?? 1) === 1,
        upiId: row.upi_id,
        upiPayeeName: row.upi_payee_name,
        provider: row.payment_gateway_provider || 'none',
        gatewayKey: row.payment_gateway_key,
        gatewaySecretMasked: maskSecret(row.payment_gateway_secret),
        hasGatewaySecret: Boolean(row.payment_gateway_secret),
        webhookSecretMasked: maskSecret(row.payment_webhook_secret),
        hasWebhookSecret: Boolean(row.payment_webhook_secret),
      },
    });
  }),
);

organizationsRouter.put(
  '/whatsapp-config',
  requireTenant,
  requireRoles('super_admin', 'org_admin'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      provider: z.enum(['none', 'meta_cloud', 'twilio', 'custom_webhook']),
      apiUrl: z.string().max(500).optional().nullable(),
      apiToken: z.string().max(1000).optional().nullable(),
      clearApiToken: z.boolean().optional(),
      phoneNumberId: z.string().max(160).optional().nullable(),
      senderNumber: z.string().max(40).optional().nullable(),
      enabled: z.boolean().default(false),
      notifyAbsent: z.boolean().default(true),
      notifyFeeDue: z.boolean().default(true),
      notifyAdmission: z.boolean().default(true),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const existing = await db.queryOne<{ whatsapp_api_token: string | null }>(
      'SELECT whatsapp_api_token FROM organizations WHERE id = $1',
      [req.tenantId],
    );
    if (!existing) throw new NotFoundError('Organization not found');

    const nextToken = data.clearApiToken
      ? null
      : data.apiToken?.trim()
        ? data.apiToken.trim()
        : existing.whatsapp_api_token;

    await db.run(
      `UPDATE organizations SET
         whatsapp_provider = $1,
         whatsapp_api_url = $2,
         whatsapp_api_token = $3,
         whatsapp_phone_number_id = $4,
         whatsapp_sender_number = $5,
         whatsapp_enabled = $6,
         whatsapp_notify_absent = $7,
         whatsapp_notify_fee_due = $8,
         whatsapp_notify_admission = $9
       WHERE id = $10`,
      [
        data.provider,
        data.apiUrl?.trim() || null,
        nextToken,
        data.phoneNumberId?.trim() || null,
        data.senderNumber?.trim() || null,
        data.enabled && data.provider !== 'none' ? 1 : 0,
        data.notifyAbsent ? 1 : 0,
        data.notifyFeeDue ? 1 : 0,
        data.notifyAdmission ? 1 : 0,
        req.tenantId,
      ],
    );

    res.json({
      saved: true,
      whatsapp: {
        provider: data.provider,
        apiUrl: data.apiUrl?.trim() || null,
        apiTokenMasked: maskSecret(nextToken),
        hasApiToken: Boolean(nextToken),
        phoneNumberId: data.phoneNumberId?.trim() || null,
        senderNumber: data.senderNumber?.trim() || null,
        enabled: data.enabled && data.provider !== 'none',
        notifyAbsent: data.notifyAbsent,
        notifyFeeDue: data.notifyFeeDue,
        notifyAdmission: data.notifyAdmission,
      },
    });
  }),
);

organizationsRouter.post(
  '/whatsapp-config/test',
  requireTenant,
  requireRoles('super_admin', 'org_admin'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      phone: z.string().min(6).max(30),
      message: z.string().min(2).max(1000).optional(),
    });
    const data = schema.parse(req.body);
    const org = await getDb().queryOne<{ name: string }>('SELECT name FROM organizations WHERE id = $1', [
      req.tenantId,
    ]);
    const result = await sendOrgWhatsappMessage({
      organizationId: req.tenantId!,
      toPhone: data.phone,
      recipientName: 'Admin Test',
      recipientType: 'custom',
      eventType: 'config_test',
      messageBody:
        data.message?.trim() ||
        `Hello from ${org?.name || 'Elvyntra EduCRM'}! Your organization WhatsApp API integration is active.`,
      sentBy: req.user!.id,
    });
    res.json({ result });
  }),
);

organizationsRouter.put(
  '/payment-config',
  requireTenant,
  requireRoles('super_admin', 'org_admin'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      publicPortalEnabled: z.boolean().optional(),
      upiId: z.string().max(120).optional().nullable(),
      upiPayeeName: z.string().max(120).optional().nullable(),
      provider: z.enum(['none', 'upi_intent', 'razorpay', 'cashfree']),
      gatewayKey: z.string().max(255).optional().nullable(),
      gatewaySecret: z.string().max(500).optional().nullable(),
      webhookSecret: z.string().max(500).optional().nullable(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const existing = await db.queryOne<{
      public_portal_enabled: number;
      payment_gateway_secret: string | null;
      payment_webhook_secret: string | null;
    }>(
      'SELECT public_portal_enabled, payment_gateway_secret, payment_webhook_secret FROM organizations WHERE id = $1',
      [req.tenantId],
    );
    if (!existing) throw new NotFoundError('Organization not found');

    const nextGatewaySecret = data.gatewaySecret?.trim()
      ? data.gatewaySecret.trim()
      : existing.payment_gateway_secret;
    const nextWebhookSecret = data.webhookSecret?.trim()
      ? data.webhookSecret.trim()
      : existing.payment_webhook_secret;

    await db.run(
      `UPDATE organizations SET
         public_portal_enabled = $1,
         upi_id = $2,
         upi_payee_name = $3,
         payment_gateway_provider = $4,
         payment_gateway_key = $5,
         payment_gateway_secret = $6,
         payment_webhook_secret = $7
       WHERE id = $8`,
      [
        data.publicPortalEnabled === undefined
          ? existing.public_portal_enabled
          : data.publicPortalEnabled
            ? 1
            : 0,
        data.upiId?.trim() || null,
        data.upiPayeeName?.trim() || null,
        data.provider,
        data.gatewayKey?.trim() || null,
        nextGatewaySecret,
        nextWebhookSecret,
        req.tenantId,
      ],
    );
    res.json({ saved: true });
  }),
);

// Academic Sessions
organizationsRouter.get(
  '/sessions',
  requireTenant,
  asyncHandler(async (req, res) => {
    const items = await getDb().query(
      'SELECT * FROM academic_sessions WHERE organization_id = $1 ORDER BY is_active DESC, start_date DESC',
      [req.tenantId],
    );
    res.json({ items });
  }),
);

organizationsRouter.post(
  '/sessions',
  requireTenant,
  requireRoles('super_admin'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      name: z.string().min(4),
      startDate: z.string().min(8),
      endDate: z.string().min(8),
      isActive: z.boolean().optional(),
    });
    const data = schema.parse(req.body);
    const id = uuidv4();
    await withTransaction(async (db) => {
      if (data.isActive) {
        await db.run('UPDATE academic_sessions SET is_active = 0 WHERE organization_id = $1', [req.tenantId]);
      }
      await db.run(
        `INSERT INTO academic_sessions (id, organization_id, name, start_date, end_date, is_active)
         VALUES ($1, $2, $3, $4, $5, $6)`,
        [id, req.tenantId, data.name.trim(), data.startDate, data.endDate, data.isActive ? 1 : 0],
      );
    });
    res.status(201).json({ item: await getDb().queryOne('SELECT * FROM academic_sessions WHERE id = $1', [id]) });
  }),
);

organizationsRouter.patch(
  '/sessions/:id/activate',
  requireTenant,
  requireRoles('super_admin'),
  asyncHandler(async (req, res) => {
    await withTransaction(async (db) => {
      const existing = await db.queryOne('SELECT id FROM academic_sessions WHERE id = $1 AND organization_id = $2', [
        req.params.id,
        req.tenantId,
      ]);
      if (!existing) throw new NotFoundError('Academic session not found');
      await db.run('UPDATE academic_sessions SET is_active = 0 WHERE organization_id = $1', [req.tenantId]);
      await db.run('UPDATE academic_sessions SET is_active = 1 WHERE id = $1', [req.params.id]);
    });
    res.json({ item: await getDb().queryOne('SELECT * FROM academic_sessions WHERE id = $1', [req.params.id]) });
  }),
);

organizationsRouter.delete(
  '/sessions/:id',
  requireTenant,
  requireRoles('super_admin'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const existing = await db.queryOne<{ id: string; is_active: number }>(
      'SELECT id, is_active FROM academic_sessions WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!existing) throw new NotFoundError('Academic session not found');
    if (existing.is_active === 1) {
      throw new AppError('Cannot delete the active academic session. Activate another session first.', 400, 'CANNOT_DELETE_ACTIVE_SESSION');
    }
    await db.run('DELETE FROM academic_sessions WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    res.json({ deleted: true });
  }),
);

// Staff Users & RBAC Accounts
organizationsRouter.get(
  '/permissions-catalog',
  requireTenant,
  requirePermission('users.manage'),
  asyncHandler((_req, res) => {
    res.json({
      modules: EDU_MODULES,
      permissions: EDU_PERMISSIONS,
      presets: ASSIGNABLE_ROLE_PRESETS,
    });
  }),
);

function serializeManagedUser(
  row: {
    id: string;
    organization_id: string | null;
    branch_id: string | null;
    branch_name?: string | null;
    email: string;
    full_name: string;
    role: UserRole;
    modules_json: string | null;
    permissions_json: string | null;
    phone: string | null;
    is_active: number;
    created_at: string;
  },
  teachingScopes: Record<string, unknown>[] = [],
) {
  const access = resolveEffectiveAccess(row.role, row.modules_json, row.permissions_json);
  return {
    id: row.id,
    organization_id: row.organization_id,
    branch_id: row.branch_id,
    branch_name: row.branch_name ?? null,
    email: row.email,
    full_name: row.full_name,
    role: row.role,
    modules: access.modules,
    permissions: access.permissions,
    phone: row.phone,
    is_active: row.is_active,
    created_at: row.created_at,
    teaching_scopes: teachingScopes,
  };
}

const teachingScopeItemSchema = z.object({
  programId: z.string().min(1),
  cohortId: z.string().nullable().optional(),
  subjectId: z.string().nullable().optional(),
  canManageStudents: z.boolean().default(false),
  canMarkAttendance: z.boolean().default(true),
  canPostNotes: z.boolean().default(true),
  isClassTeacher: z.boolean().default(false),
});

async function replaceUserTeachingScopes(
  db: ReturnType<typeof getDb>,
  organizationId: string,
  userId: string,
  scopes: Array<z.infer<typeof teachingScopeItemSchema>>,
): Promise<void> {
  for (const s of scopes) {
    await assertOrgScoped(db, 'academic_programs', s.programId, organizationId, 'Class / Program');
    await assertOrgScoped(db, 'academic_cohorts', s.cohortId ?? undefined, organizationId, 'Section / Cohort');
    await assertOrgScoped(db, 'subjects', s.subjectId ?? undefined, organizationId, 'Subject');
  }
  await db.run('DELETE FROM user_teaching_scopes WHERE organization_id = $1 AND user_id = $2', [organizationId, userId]);
  for (const s of scopes) {
    await db.run(
      `INSERT INTO user_teaching_scopes (
         id, organization_id, user_id, program_id, cohort_id, subject_id,
         can_manage_students, can_mark_attendance, can_post_notes, is_class_teacher
       ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
      [
        uuidv4(),
        organizationId,
        userId,
        s.programId,
        s.cohortId || null,
        s.subjectId || null,
        s.isClassTeacher || s.canManageStudents ? 1 : 0,
        s.isClassTeacher || s.canMarkAttendance ? 1 : 0,
        s.isClassTeacher || s.canPostNotes ? 1 : 0,
        s.isClassTeacher ? 1 : 0,
      ],
    );
  }
}

async function fetchTeachingScopesMap(
  db: ReturnType<typeof getDb>,
  organizationId: string,
  userIds: string[],
): Promise<Map<string, Record<string, unknown>[]>> {
  const map = new Map<string, Record<string, unknown>[]>();
  if (userIds.length === 0) return map;
  const rows = await db.query<Record<string, unknown> & { user_id: string }>(
    `SELECT uts.*, p.name AS program_name, c.name AS cohort_name, sub.name AS subject_name
     FROM user_teaching_scopes uts
     LEFT JOIN academic_programs p ON p.id = uts.program_id
     LEFT JOIN academic_cohorts c ON c.id = uts.cohort_id
     LEFT JOIN subjects sub ON sub.id = uts.subject_id
     WHERE uts.organization_id = $1
       AND uts.user_id IN (${userIds.map((_u, i) => `$${i + 2}`).join(',')})
     ORDER BY p.name ASC, c.name ASC, sub.name ASC`,
    [organizationId, ...userIds],
  );
  for (const r of rows) {
    const list = map.get(r.user_id) || [];
    list.push(r);
    map.set(r.user_id, list);
  }
  return map;
}

function assertActorCanTouchUser(actor: AuthUser, targetRole: UserRole): void {
  if (targetRole === 'super_admin' && actor.role !== 'super_admin') {
    throw new ForbiddenError('Only Super Admin can modify a Super Admin account');
  }
  if (targetRole === 'org_admin' && !isAdminRole(actor.role)) {
    throw new ForbiddenError('Only an Organization Admin or Super Admin can manage an Admin account');
  }
}

function assertActorCanAssignRoleAndAccess(
  actor: AuthUser,
  nextRole: UserRole,
  access: { modules: string[]; permissions: string[] },
): void {
  if (isAdminRole(actor.role)) return;
  if (nextRole === 'org_admin' || nextRole === 'super_admin') {
    throw new ForbiddenError('Only an Organization Admin or Super Admin can assign the Admin role');
  }
  const actorMods = new Set(actor.modules);
  const actorPerms = new Set(actor.permissions);
  if (access.modules.some((m) => !actorMods.has(m)) || access.permissions.some((p) => !actorPerms.has(p))) {
    throw new ForbiddenError('You cannot grant modules or permissions that your account does not hold');
  }
}

organizationsRouter.get(
  '/users',
  requireTenant,
  requirePermission('users.manage'),
  asyncHandler(async (req, res) => {
    const search = typeof req.query.search === 'string' ? req.query.search.trim() : null;
    const roleFilter = typeof req.query.role === 'string' && req.query.role.trim() ? req.query.role.trim() : null;
    const statusFilter = typeof req.query.status === 'string' && req.query.status.trim() ? req.query.status.trim() : null;
    const paging = parsePagination(req.query as Record<string, unknown>, 100, 500);

    const params: unknown[] = [req.tenantId];
    let whereSql = "WHERE u.organization_id = ? AND u.role != 'student'";
    if (req.user!.role !== 'super_admin') {
      whereSql += " AND u.role != 'super_admin'";
    }
    if (roleFilter === 'student') {
      return res.json(buildPaginatedResponse([], 0, paging));
    }
    if (roleFilter) {
      whereSql += ' AND u.role = ?';
      params.push(roleFilter);
    }
    if (statusFilter === 'active') {
      whereSql += ' AND u.is_active = 1';
    } else if (statusFilter === 'suspended' || statusFilter === 'inactive') {
      whereSql += ' AND u.is_active = 0';
    }
    if (search) {
      whereSql += ' AND (u.full_name ILIKE ? OR u.email ILIKE ? OR u.phone ILIKE ? OR u.role ILIKE ?)';
      const like = `%${search}%`;
      params.push(like, like, like, like);
    }

    const db = getDb();
    const total = (await db.queryOne<{ cnt: number }>(`SELECT COUNT(*)::int AS cnt FROM users u ${whereSql}`, params))?.cnt ?? 0;
    const rows = await db.query<Parameters<typeof serializeManagedUser>[0]>(
      `SELECT u.id, u.organization_id, u.branch_id, b.name AS branch_name, u.email, u.full_name, u.role,
              u.modules_json, u.permissions_json, u.phone, u.is_active, u.created_at
       FROM users u
       LEFT JOIN branches b ON b.id = u.branch_id
       ${whereSql}
       ORDER BY u.created_at DESC
       LIMIT ? OFFSET ?`,
      [...params, paging.limit, paging.offset],
    );
    const scopeMap = await fetchTeachingScopesMap(
      db,
      req.tenantId!,
      rows.map((r) => r.id),
    );
    res.json(buildPaginatedResponse(rows.map((r) => serializeManagedUser(r, scopeMap.get(r.id) || [])), total, paging));
  }),
);

organizationsRouter.post(
  '/users',
  requireTenant,
  requirePermission('users.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      email: z.string().email().max(200),
      password: z.string().min(6).max(200),
      fullName: z.string().min(2).max(160),
      role: z.enum(['org_admin', 'accountant', 'hr_manager', 'admissions_counselor', 'staff']).default('staff'),
      modules: z.array(z.string().max(64)).max(32).optional(),
      permissions: z.array(z.string().max(64)).max(128).optional(),
      branchId: z.string().nullable().optional(),
      phone: z.string().max(40).optional(),
      employeeId: z.string().optional(),
      createEmployeeProfile: z.boolean().optional(),
      department: z.string().max(80).optional(),
      designation: z.string().max(80).optional(),
      employeeType: z.enum(['teaching', 'non_teaching']).optional(),
      geofenceExempt: z.boolean().optional(),
      teachingScopes: z.array(teachingScopeItemSchema).max(100).optional(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    await assertOrgScoped(db, 'branches', data.branchId ?? undefined, req.tenantId!, 'Branch');
    const id = uuidv4();

    let access: { modules: string[]; permissions: string[] };
    if (data.role === 'org_admin') {
      access = { modules: [...ALL_MODULE_IDS], permissions: [...ALL_PERMISSION_IDS] };
    } else if (data.modules !== undefined || data.permissions !== undefined) {
      access = sanitizeModulesAndPermissions(data.modules ?? [], data.permissions ?? []);
    } else {
      const preset = ROLE_PRESETS[data.role] || ROLE_PRESETS.staff;
      access = { modules: [...preset.modules], permissions: [...preset.permissions] };
    }

    assertActorCanAssignRoleAndAccess(req.user!, data.role, access);

    const passwordHash = await bcrypt.hash(data.password, 10);
    await db.run(
      `INSERT INTO users (
         id, organization_id, branch_id, email, password_hash, full_name,
         role, modules_json, permissions_json, phone, is_active
       ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 1)`,
      [
        id,
        req.tenantId,
        data.branchId || null,
        data.email.trim().toLowerCase(),
        passwordHash,
        data.fullName.trim(),
        data.role,
        JSON.stringify(access.modules),
        JSON.stringify(access.permissions),
        data.phone?.trim() || null,
      ],
    );

    if (data.employeeId) {
      await db.run(
        'UPDATE employees SET user_id = $1 WHERE id = $2 AND organization_id = $3 AND user_id IS NULL',
        [id, data.employeeId, req.tenantId],
      );
    } else {
      const matchEmp = await db.queryOne<{ id: string }>(
        'SELECT id FROM employees WHERE organization_id = $1 AND LOWER(email) = LOWER($2) AND user_id IS NULL LIMIT 1',
        [req.tenantId, data.email.trim()],
      );
      if (matchEmp) {
        await db.run('UPDATE employees SET user_id = $1 WHERE id = $2', [id, matchEmp.id]);
      } else if (data.createEmployeeProfile) {
        const empId = uuidv4();
        const empCode = await nextSequenceNo(db, 'employees', 'employee_code', req.tenantId!, 'EMP');
        const parts = data.fullName.trim().split(/\s+/);
        const firstName = parts[0] || data.fullName.trim();
        const lastName = parts.slice(1).join(' ') || '-';
        await db.run(
          `INSERT INTO employees (
             id, organization_id, branch_id, user_id, employee_code, first_name, last_name,
             email, phone, department, designation, employee_type, employment_status,
             joining_date, geofence_exempt
           ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, 'active', $13, $14)`,
          [
            empId,
            req.tenantId,
            data.branchId || null,
            id,
            empCode,
            firstName,
            lastName,
            data.email.trim().toLowerCase(),
            data.phone?.trim() || '0000000000',
            data.department?.trim() || 'General',
            data.designation?.trim() || data.role.replace(/_/g, ' '),
            data.employeeType || 'non_teaching',
            new Date().toISOString().slice(0, 10),
            data.geofenceExempt ? 1 : 0,
          ],
        );
      }
    }
    if (data.teachingScopes && data.teachingScopes.length > 0) {
      await replaceUserTeachingScopes(db, req.tenantId!, id, data.teachingScopes);
    }
    const row = (await db.queryOne<Parameters<typeof serializeManagedUser>[0]>(
      `SELECT u.id, u.organization_id, u.branch_id, b.name AS branch_name, u.email, u.full_name, u.role,
              u.modules_json, u.permissions_json, u.phone, u.is_active, u.created_at
       FROM users u LEFT JOIN branches b ON b.id = u.branch_id WHERE u.id = $1`,
      [id],
    ))!;
    const scopeMap = await fetchTeachingScopesMap(db, req.tenantId!, [id]);
    res.status(201).json({ item: serializeManagedUser(row, scopeMap.get(id) || []) });
  }),
);

organizationsRouter.patch(
  '/users/:id',
  requireTenant,
  requirePermission('users.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      role: z.enum(['org_admin', 'accountant', 'hr_manager', 'admissions_counselor', 'staff']).optional(),
      modules: z.array(z.string().max(64)).max(32).optional(),
      permissions: z.array(z.string().max(64)).max(128).optional(),
      isActive: z.boolean().optional(),
      branchId: z.string().nullable().optional(),
      fullName: z.string().min(2).max(160).optional(),
      phone: z.string().max(40).optional(),
      teachingScopes: z.array(teachingScopeItemSchema).max(100).optional(),
    });
    const data = schema.parse(req.body);
    const db = getDb();
    const existing = await db.queryOne<{
      id: string;
      role: UserRole;
      modules_json: string;
      permissions_json: string;
      token_version: number;
      branch_id: string | null;
    }>('SELECT id, role, modules_json, permissions_json, token_version, branch_id FROM users WHERE id = $1 AND organization_id = $2', [
      req.params.id,
      req.tenantId,
    ]);
    if (existing?.role === 'student') {
      throw new ForbiddenError('Student accounts are managed strictly in Students & Docs, not Users & Access');
    }
    if (!existing) throw new NotFoundError('User not found in organization');
    assertActorCanTouchUser(req.user!, existing.role);

    if (data.branchId) {
      await assertOrgScoped(db, 'branches', data.branchId, req.tenantId!, 'Branch');
    }

    const effectiveRole = data.role ?? existing.role;
    let modulesJson: string | null = null;
    let permsJson: string | null = null;
    let nextAccessForCheck: { modules: string[]; permissions: string[] };

    if (effectiveRole === 'org_admin') {
      nextAccessForCheck = { modules: [...ALL_MODULE_IDS], permissions: [...ALL_PERMISSION_IDS] };
      modulesJson = JSON.stringify(nextAccessForCheck.modules);
      permsJson = JSON.stringify(nextAccessForCheck.permissions);
    } else if (data.modules !== undefined || data.permissions !== undefined) {
      const currentEffective = resolveEffectiveAccess(effectiveRole, existing.modules_json, existing.permissions_json);
      nextAccessForCheck = sanitizeModulesAndPermissions(
        data.modules ?? currentEffective.modules,
        data.permissions ?? currentEffective.permissions,
      );
      modulesJson = JSON.stringify(nextAccessForCheck.modules);
      permsJson = JSON.stringify(nextAccessForCheck.permissions);
    } else if (data.role !== undefined && data.role !== existing.role) {
      // Role switched without explicit permissions: reset to new role preset so old elevated perms do not linger.
      const preset = ROLE_PRESETS[effectiveRole] || ROLE_PRESETS.staff;
      nextAccessForCheck = { modules: [...preset.modules], permissions: [...preset.permissions] };
      modulesJson = JSON.stringify(nextAccessForCheck.modules);
      permsJson = JSON.stringify(nextAccessForCheck.permissions);
    } else {
      nextAccessForCheck = resolveEffectiveAccess(effectiveRole, existing.modules_json, existing.permissions_json);
    }

    assertActorCanAssignRoleAndAccess(req.user!, effectiveRole, nextAccessForCheck);

    // Prevent an admin from locking themselves out by deactivating or removing their own users.manage access
    if (existing.id === req.user!.id) {
      if (data.isActive === false) {
        throw new AppError('You cannot deactivate your own signed-in account', 400, 'CANNOT_LOCK_SELF');
      }
      if (effectiveRole !== 'org_admin' && effectiveRole !== 'super_admin') {
        if (!nextAccessForCheck.modules.includes('org_settings') || !nextAccessForCheck.permissions.includes('users.manage')) {
          throw new AppError('You cannot remove Users & Access management from your own account', 400, 'CANNOT_LOCK_SELF');
        }
      }
    }

    const nextBranchId = data.branchId === undefined ? existing.branch_id : data.branchId;
    const revokeTokens = data.isActive === false ? (existing.token_version ?? 1) + 1 : existing.token_version ?? 1;

    await db.run(
      `UPDATE users SET
         role = COALESCE($1, role),
         modules_json = COALESCE($2, modules_json),
         permissions_json = COALESCE($3, permissions_json),
         is_active = COALESCE($4, is_active),
         branch_id = $5,
         full_name = COALESCE($6, full_name),
         phone = COALESCE($7, phone),
         token_version = $8
       WHERE id = $9 AND organization_id = $10`,
      [
        data.role ?? null,
        modulesJson,
        permsJson,
        data.isActive === undefined ? null : data.isActive ? 1 : 0,
        nextBranchId,
        data.fullName?.trim() ?? null,
        data.phone !== undefined ? (data.phone.trim() || null) : null,
        revokeTokens,
        req.params.id,
        req.tenantId,
      ],
    );
    const targetUserId = req.params.id as string;
    if (data.teachingScopes !== undefined) {
      await replaceUserTeachingScopes(db, req.tenantId!, targetUserId, data.teachingScopes);
    }
    const row = (await db.queryOne<Parameters<typeof serializeManagedUser>[0]>(
      `SELECT u.id, u.organization_id, u.branch_id, b.name AS branch_name, u.email, u.full_name, u.role,
              u.modules_json, u.permissions_json, u.phone, u.is_active, u.created_at
       FROM users u LEFT JOIN branches b ON b.id = u.branch_id WHERE u.id = $1`,
      [targetUserId],
    ))!;
    const scopeMap = await fetchTeachingScopesMap(db, req.tenantId!, [targetUserId]);
    res.json({ item: serializeManagedUser(row, scopeMap.get(targetUserId) || []) });
  }),
);

organizationsRouter.post(
  '/users/:id/reset-password',
  (req, res, next) => {
    if (req.user?.role === 'super_admin') return next();
    return requireTenant(req, res, next);
  },
  requirePermission('users.manage'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      newPassword: z.string().min(6).max(200),
      currentPassword: z.string().max(200).optional(),
    });
    const { newPassword, currentPassword } = schema.parse(req.body);
    const db = getDb();
    const target = await db.queryOne<{
      id: string;
      organization_id: string | null;
      role: UserRole;
      password_hash: string;
      token_version: number;
    }>('SELECT id, organization_id, role, password_hash, token_version FROM users WHERE id = $1', [req.params.id]);

    if (!target) {
      throw new NotFoundError('User not found in organization');
    }
    if (req.user!.role !== 'super_admin' && target.organization_id !== req.tenantId) {
      throw new NotFoundError('User not found in organization');
    }
    if (target.role === 'student') {
      throw new ForbiddenError('Student passwords must be managed in Students & Docs');
    }
    assertActorCanTouchUser(req.user!, target.role);

    const isSelf = target.id === req.user!.id;
    if (isSelf) {
      if (!currentPassword || currentPassword.length < 4) {
        throw new AppError(
          'Current password is required to reset your own admin password',
          400,
          'CURRENT_PASSWORD_REQUIRED',
        );
      }
      if (!(await bcrypt.compare(currentPassword, target.password_hash))) {
        throw new AppError('Current password is incorrect', 400, 'INVALID_PASSWORD');
      }
    }

    const nextHash = await bcrypt.hash(newPassword, 10);
    const nextTv = (target.token_version ?? 1) + 1;
    await db.run('UPDATE users SET password_hash = $1, token_version = $2 WHERE id = $3', [nextHash, nextTv, target.id]);

    if (isSelf) {
      const token = signAuthToken({
        id: target.id,
        role: target.role,
        organizationId: target.organization_id,
        tokenVersion: nextTv,
      });
      res.json({ message: 'Password reset successfully', token });
      return;
    }

    res.json({ message: 'Password reset successfully' });
  }),
);

organizationsRouter.delete(
  '/users/:id',
  requireTenant,
  requirePermission('users.manage'),
  asyncHandler(async (req, res) => {
    const targetId = req.params.id;
    const db = getDb();
    const target = await db.queryOne<{ id: string; role: UserRole }>(
      'SELECT id, role FROM users WHERE id = $1 AND organization_id = $2',
      [targetId, req.tenantId],
    );

    if (!target) throw new NotFoundError('User not found in organization');
    if (target.role === 'student') {
      throw new ForbiddenError('Student accounts must be deleted from Students & Docs');
    }
    if (target.id === req.user!.id) {
      throw new AppError('You cannot delete your own signed-in account', 400, 'CANNOT_DELETE_SELF');
    }
    assertActorCanTouchUser(req.user!, target.role);

    await db.run('DELETE FROM users WHERE id = $1 AND organization_id = $2', [targetId, req.tenantId]);
    res.json({ message: 'User account deleted' });
  }),
);
