import fs from 'node:fs';
import path from 'node:path';
import { env } from '../config/env.js';
import type { DbClient } from '../db/connection.js';
import { NotFoundError } from './errors.js';

export function programDisplaySql(alias = 'p'): string {
  return `CASE WHEN NULLIF(TRIM(${alias}.code), '') IS NOT NULL THEN ${alias}.name || ' (' || ${alias}.code || ')' ELSE ${alias}.name END`;
}

/**
 * Returns the next sequential document/record code for an organization using
 * an O(1) persistent counter row instead of scanning all historical rows.
 */
export async function nextSequenceNo(
  db: DbClient,
  table: 'fee_invoices' | 'fee_payments' | 'students' | 'admission_inquiries' | 'certificates' | 'employees' | 'admit_cards',
  column: string,
  organizationId: string,
  prefix: string,
): Promise<string> {
  const year = new Date().getFullYear();
  const scopeKey = `${table}:${prefix}:${year}`;
  const existingCounter = await db.queryOne<{ last_seq: number }>(
    'SELECT last_seq FROM sequence_counters WHERE organization_id = $1 AND scope_key = $2',
    [organizationId, scopeKey],
  );

  let maxSeq = existingCounter?.last_seq ?? 0;

  if (!existingCounter) {
    // One-time initialization from existing data so legacy DBs continue sequentially.
    const pattern = `${prefix}-${year}-%`;
    const rows = await db.query<{ code: string }>(
      `SELECT ${column} AS code FROM ${table} WHERE organization_id = $1 AND ${column} LIKE $2`,
      [organizationId, pattern],
    );
    for (const r of rows) {
      const match = String(r.code || '').match(/(\d+)$/);
      if (match) {
        const n = Number.parseInt(match[1], 10);
        if (!Number.isNaN(n) && n > maxSeq) {
          maxSeq = n;
        }
      }
    }
    // Also inspect non-year-prefixed legacy codes when no year-matched rows were found.
    if (maxSeq === 0) {
      const allLatest = await db.query<{ code: string }>(
        `SELECT ${column} AS code FROM ${table} WHERE organization_id = $1`,
        [organizationId],
      );
      for (const r of allLatest) {
        const match = String(r.code || '').match(/(\d+)$/);
        if (match) {
          const n = Number.parseInt(match[1], 10);
          if (!Number.isNaN(n) && n > maxSeq) {
            maxSeq = n;
          }
        }
      }
    }
  }

  let candidateSeq = maxSeq + 1;
  let candidateCode = `${prefix}-${year}-${String(candidateSeq).padStart(4, '0')}`;
  // Guard against collisions if a user previously supplied a custom code matching the sequence format.
  while (
    await db.queryOne(`SELECT 1 AS found FROM ${table} WHERE organization_id = $1 AND ${column} = $2`, [
      organizationId,
      candidateCode,
    ])
  ) {
    candidateSeq += 1;
    candidateCode = `${prefix}-${year}-${String(candidateSeq).padStart(4, '0')}`;
  }

  await db.run(
    `INSERT INTO sequence_counters (organization_id, scope_key, last_seq)
     VALUES ($1, $2, $3)
     ON CONFLICT (organization_id, scope_key) DO UPDATE SET last_seq = EXCLUDED.last_seq`,
    [organizationId, scopeKey, candidateSeq],
  );

  return candidateCode;
}

/**
 * Generates a unique, non-repeating school-prefixed Student Admission ID
 * formatted as `<orgCode><year><4-digit-seq>` (e.g. `lps20260001`).
 */
export async function nextStudentAdmissionNo(db: DbClient, organizationId: string): Promise<string> {
  const org = await db.queryOne<{ code: string }>('SELECT code FROM organizations WHERE id = $1', [organizationId]);
  const rawCode = (org?.code || 'stu').toLowerCase().replace(/[^a-z0-9]/g, '');
  const prefix = rawCode || 'stu';
  const year = new Date().getFullYear();
  const basePrefix = `${prefix}${year}`;
  const scopeKey = `students:id:${prefix}:${year}`;

  const existingCounter = await db.queryOne<{ last_seq: number }>(
    'SELECT last_seq FROM sequence_counters WHERE organization_id = $1 AND scope_key = $2',
    [organizationId, scopeKey],
  );

  let maxSeq = existingCounter?.last_seq ?? 0;
  if (!existingCounter) {
    const rows = await db.query<{ admission_no: string }>(
      'SELECT admission_no FROM students WHERE organization_id = $1 AND LOWER(admission_no) LIKE $2',
      [organizationId, `${basePrefix}%`],
    );
    for (const r of rows) {
      const suffix = String(r.admission_no || '').slice(basePrefix.length);
      if (/^\d+$/.test(suffix)) {
        const n = Number.parseInt(suffix, 10);
        if (!Number.isNaN(n) && n > maxSeq) {
          maxSeq = n;
        }
      }
    }
  }

  let candidateSeq = maxSeq + 1;
  let candidateId = `${basePrefix}${String(candidateSeq).padStart(4, '0')}`;
  while (
    await db.queryOne('SELECT 1 AS found FROM students WHERE organization_id = $1 AND LOWER(admission_no) = LOWER($2)', [
      organizationId,
      candidateId,
    ])
  ) {
    candidateSeq += 1;
    candidateId = `${basePrefix}${String(candidateSeq).padStart(4, '0')}`;
  }

  await db.run(
    `INSERT INTO sequence_counters (organization_id, scope_key, last_seq)
     VALUES ($1, $2, $3)
     ON CONFLICT (organization_id, scope_key) DO UPDATE SET last_seq = EXCLUDED.last_seq`,
    [organizationId, scopeKey, candidateSeq],
  );

  return candidateId;
}

export function roundMoney(val: number): number {
  return Math.round(val * 100) / 100;
}

export type TenantScopedTable =
  | 'branches'
  | 'academic_sessions'
  | 'academic_programs'
  | 'academic_cohorts'
  | 'subjects'
  | 'employees'
  | 'students'
  | 'fee_heads'
  | 'fee_structures'
  | 'leave_types'
  | 'users';

export async function assertOrgScoped(
  db: DbClient,
  table: TenantScopedTable,
  id: string | null | undefined,
  organizationId: string,
  label: string,
): Promise<void> {
  if (!id) return;
  const row = await db.queryOne(`SELECT id FROM ${table} WHERE id = $1 AND organization_id = $2`, [
    id,
    organizationId,
  ]);
  if (!row) {
    throw new NotFoundError(`${label} not found in this organization`);
  }
}

export function safeResolveUploadPath(storedPath: string | null | undefined): string | null {
  if (!storedPath) return null;
  const uploadRoot = path.resolve(env.uploadDir);
  const resolved = path.resolve(storedPath);
  if (resolved !== uploadRoot && !resolved.startsWith(uploadRoot + path.sep)) {
    return null;
  }
  return resolved;
}

export function unlinkSafe(filePath: string | null | undefined): void {
  const resolved = safeResolveUploadPath(filePath);
  if (resolved && fs.existsSync(resolved)) {
    try {
      fs.unlinkSync(resolved);
    } catch {
      // Best-effort cleanup
    }
  }
}

export function matchesMagicBytes(filePath: string, ext: string): boolean {
  try {
    const fd = fs.openSync(filePath, 'r');
    const buf = Buffer.alloc(16);
    const bytesRead = fs.readSync(fd, buf, 0, 16, 0);
    fs.closeSync(fd);
    if (bytesRead < 4) return false;

    switch (ext.toLowerCase()) {
      case '.pdf':
        return buf.subarray(0, 5).toString('ascii') === '%PDF-';
      case '.png':
        return buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47;
      case '.jpg':
      case '.jpeg':
        return buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff;
      case '.webp':
        return (
          bytesRead >= 12 &&
          buf.subarray(0, 4).toString('ascii') === 'RIFF' &&
          buf.subarray(8, 12).toString('ascii') === 'WEBP'
        );
      case '.doc':
        return buf[0] === 0xd0 && buf[1] === 0xcf && buf[2] === 0x11 && buf[3] === 0xe0;
      case '.docx':
        return buf[0] === 0x50 && buf[1] === 0x4b && buf[2] === 0x03 && buf[3] === 0x04;
      default:
        return false;
    }
  } catch {
    return false;
  }
}
