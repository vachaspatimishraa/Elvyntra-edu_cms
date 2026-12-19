import fs from 'node:fs';
import { Router } from 'express';
import { getPlatformBrand } from '../config/platform.js';
import { getDb } from '../db/connection.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { formatDualBranding, type OrganizationRow } from '../utils/branding.js';
import { NotFoundError } from '../utils/errors.js';
import { safeResolveUploadPath } from '../utils/validation.js';

export const brandingRouter = Router();

brandingRouter.get(
  '/',
  asyncHandler(async (req, res) => {
    const db = getDb();
    const platform = getPlatformBrand();
    const orgCode = String(req.query.orgCode || platform.defaultOrgCode || '').trim();
    const domain = String(req.query.domain || req.headers.host || '')
      .split(':')[0]
      .trim()
      .toLowerCase();

    let org: OrganizationRow | undefined;
    if (orgCode) {
      org = await db.queryOne<OrganizationRow>(
        "SELECT * FROM organizations WHERE UPPER(code) = UPPER($1) AND status = 'active'",
        [orgCode],
      );
    } else if (domain && domain !== 'localhost' && domain !== '127.0.0.1') {
      org = await db.queryOne<OrganizationRow>(
        "SELECT * FROM organizations WHERE LOWER(custom_domain) = $1 AND status = 'active'",
        [domain],
      );
    }

    res.json(formatDualBranding(org || null));
  }),
);

brandingRouter.get(
  '/logo/:orgId',
  asyncHandler(async (req, res) => {
    const org = await getDb().queryOne<{ logo_path: string | null }>(
      "SELECT logo_path FROM organizations WHERE id = $1 AND status = 'active'",
      [req.params.orgId],
    );
    const resolved = safeResolveUploadPath(org?.logo_path);
    if (!resolved || !fs.existsSync(resolved)) {
      throw new NotFoundError('Organization logo not found');
    }
    res.sendFile(resolved);
  }),
);

brandingRouter.get(
  '/student-logo/:orgId',
  asyncHandler(async (req, res) => {
    const org = await getDb().queryOne<{ student_app_logo_path: string | null }>(
      "SELECT student_app_logo_path FROM organizations WHERE id = $1 AND status = 'active'",
      [req.params.orgId],
    );
    const resolved = safeResolveUploadPath(org?.student_app_logo_path);
    if (!resolved || !fs.existsSync(resolved)) {
      throw new NotFoundError('Student app logo not found');
    }
    res.sendFile(resolved);
  }),
);
