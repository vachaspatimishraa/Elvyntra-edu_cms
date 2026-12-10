import type { NextFunction, Request, Response } from 'express';
import jwt from 'jsonwebtoken';
import { env } from '../config/env.js';
import { resolveEffectiveAccess } from '../config/permissions.js';
import { getDb } from '../db/connection.js';
import type { AuthUser, UserRole } from '../types/express.js';
import { UnauthorizedError } from '../utils/errors.js';

interface JwtPayload {
  sub: string;
  role: UserRole;
  organizationId: string | null;
  tv?: number;
}

export function signAuthToken(user: {
  id: string;
  role: UserRole;
  organizationId: string | null;
  tokenVersion?: number;
}): string {
  return jwt.sign(
    { sub: user.id, role: user.role, organizationId: user.organizationId, tv: user.tokenVersion ?? 1 },
    env.jwtSecret,
    { expiresIn: env.jwtExpiresIn as jwt.SignOptions['expiresIn'] },
  );
}

export function extractBearerToken(req: Request): string | null {
  const header = req.headers.authorization;
  if (header && header.startsWith('Bearer ')) {
    return header.slice(7).trim();
  }
  return null;
}

export async function requireAuth(req: Request, _res: Response, next: NextFunction): Promise<void> {
  const token = extractBearerToken(req);
  if (!token) {
    return next(new UnauthorizedError('Missing Bearer authentication token'));
  }

  let decoded: JwtPayload;
  try {
    decoded = jwt.verify(token, env.jwtSecret) as JwtPayload;
  } catch {
    return next(new UnauthorizedError('Invalid or expired authentication token'));
  }

  try {
    const db = getDb();
    const row = await db.queryOne<{
      id: string;
      organization_id: string | null;
      branch_id: string | null;
      email: string;
      full_name: string;
      role: UserRole;
      modules_json: string | null;
      permissions_json: string | null;
      is_active: number;
      token_version: number;
    }>(
      `SELECT id, organization_id, branch_id, email, full_name, role, modules_json, permissions_json, is_active, token_version
       FROM users WHERE id = $1`,
      [decoded.sub],
    );

    if (!row || row.is_active !== 1) {
      return next(new UnauthorizedError('User account is inactive or missing'));
    }

    if (typeof decoded.tv !== 'number' || decoded.tv !== row.token_version) {
      return next(new UnauthorizedError('Session invalidated. Please sign in again.'));
    }

    if (row.role !== 'super_admin' && row.organization_id) {
      const org = await db.queryOne<{ status: string }>('SELECT status FROM organizations WHERE id = $1', [
        row.organization_id,
      ]);
      if (!org || org.status !== 'active') {
        return next(new UnauthorizedError('Organization account is suspended or missing'));
      }
    }

    const access = resolveEffectiveAccess(row.role, row.modules_json, row.permissions_json);

    const authUser: AuthUser = {
      id: row.id,
      organizationId: row.organization_id,
      branchId: row.branch_id,
      email: row.email,
      fullName: row.full_name,
      role: row.role,
      modules: access.modules,
      permissions: access.permissions,
    };

    req.user = authUser;
    next();
  } catch (err) {
    next(err);
  }
}
