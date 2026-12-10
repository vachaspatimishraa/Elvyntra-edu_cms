import type { NextFunction, Request, Response } from 'express';
import { getDb } from '../db/connection.js';
import { AppError, ForbiddenError, NotFoundError, UnauthorizedError } from '../utils/errors.js';

/**
 * Resolves the effective tenant organization ID for the request.
 * Regular staff are strictly bound to their own organization_id (any mismatched
 * X-Organization-Id header is rejected to prevent cross-tenant tampering).
 * Super Admins can scope any request to a chosen organization via X-Organization-Id.
 */
export async function requireTenant(req: Request, _res: Response, next: NextFunction): Promise<void> {
  if (!req.user) {
    return next(new UnauthorizedError());
  }

  try {
    const headerOrgId = typeof req.headers['x-organization-id'] === 'string'
      ? req.headers['x-organization-id'].trim()
      : '';

    let targetOrgId = req.user.organizationId || '';
    const db = getDb();

    if (req.user.role === 'super_admin') {
      if (headerOrgId) {
        targetOrgId = headerOrgId;
      } else if (!targetOrgId) {
        const firstOrg = await db.queryOne<{ id: string }>(
          "SELECT id FROM organizations WHERE status = 'active' ORDER BY created_at ASC LIMIT 1",
        );
        if (firstOrg) {
          targetOrgId = firstOrg.id;
        }
      }
    } else {
      if (!targetOrgId) {
        return next(new ForbiddenError('User is not assigned to an organization'));
      }
      if (headerOrgId && headerOrgId !== targetOrgId) {
        return next(new ForbiddenError('Cross-organization access is forbidden'));
      }
    }

    if (!targetOrgId) {
      return next(new AppError('No organization selected for request', 400, 'TENANT_REQUIRED'));
    }

    const orgExists = await db.queryOne<{ id: string; status: string }>(
      'SELECT id, status FROM organizations WHERE id = $1',
      [targetOrgId],
    );

    if (!orgExists) {
      return next(new NotFoundError('Selected organization does not exist'));
    }

    if (req.user.role !== 'super_admin' && orgExists.status !== 'active') {
      return next(new ForbiddenError('Selected organization account is suspended'));
    }

    req.tenantId = orgExists.id;
    next();
  } catch (err) {
    next(err);
  }
}
