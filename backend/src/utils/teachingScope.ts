import { isAdminRole } from '../config/permissions.js';
import type { DbClient } from '../db/connection.js';
import type { UserRole } from '../types/express.js';
import { ForbiddenError } from './errors.js';

export type ScopeCapability =
  | 'students_view'
  | 'students_manage'
  | 'attendance'
  | 'notes'
  | 'calendar'
  | 'academics'
  | 'exams';

export interface TeachingScopeRow {
  id: string;
  program_id: string;
  cohort_id: string | null;
  subject_id: string | null;
  can_manage_students: number;
  can_mark_attendance: number;
  can_post_notes: number;
  is_class_teacher?: number;
  program_name?: string | null;
  cohort_name?: string | null;
  subject_name?: string | null;
}

export interface TeachingScopeContext {
  isScoped: boolean;
  scopes: TeachingScopeRow[];
}

export function scopeMatchesCapability(scope: TeachingScopeRow, capability: ScopeCapability): boolean {
  const isCT = Number(scope.is_class_teacher) === 1;
  switch (capability) {
    case 'students_view':
      return isCT || Number(scope.can_manage_students) === 1 || Number(scope.can_mark_attendance) === 1 || Boolean(scope.subject_id);
    case 'students_manage':
      return isCT || Number(scope.can_manage_students) === 1;
    case 'attendance':
      return isCT || Number(scope.can_mark_attendance) === 1;
    case 'notes':
      return isCT || Number(scope.can_post_notes) === 1;
    case 'calendar':
    case 'academics':
    case 'exams':
      return (
        isCT ||
        Number(scope.can_manage_students) === 1 ||
        Number(scope.can_mark_attendance) === 1 ||
        Number(scope.can_post_notes) === 1
      );
  }
}

/**
 * Loads class-wise and subject-wise teaching scopes for a user.
 * Admins and users with zero scope rows retain unrestricted org access (`isScoped: false`).
 */
export async function getUserTeachingScopes(
  db: DbClient,
  organizationId: string,
  userId: string,
  role: UserRole,
): Promise<TeachingScopeContext> {
  if (isAdminRole(role) || role === 'student') {
    return { isScoped: false, scopes: [] };
  }

  const scopes = await db.query<TeachingScopeRow>(
    `SELECT uts.*,
            p.name AS program_name,
            c.name AS cohort_name,
            sub.name AS subject_name
     FROM user_teaching_scopes uts
     LEFT JOIN academic_programs p ON p.id = uts.program_id
     LEFT JOIN academic_cohorts c ON c.id = uts.cohort_id
     LEFT JOIN subjects sub ON sub.id = uts.subject_id
     WHERE uts.organization_id = $1 AND uts.user_id = $2
     ORDER BY p.name ASC, c.name ASC, sub.name ASC`,
    [organizationId, userId],
  );

  return {
    isScoped: scopes.length > 0,
    scopes,
  };
}

export function allowedProgramIds(ctx: TeachingScopeContext, capability?: ScopeCapability): string[] {
  if (!ctx.isScoped) return [];
  const filtered = capability ? ctx.scopes.filter((s) => scopeMatchesCapability(s, capability)) : ctx.scopes;
  return Array.from(new Set(filtered.map((s) => s.program_id)));
}

export function allowedSubjectIds(ctx: TeachingScopeContext, programId?: string | null): string[] | null {
  if (!ctx.isScoped) return null;
  const relevant = ctx.scopes.filter(
    (s) => Number(s.can_post_notes) === 1 && (!programId || s.program_id === programId),
  );
  if (relevant.some((s) => !s.subject_id)) return null; // null means all subjects in that class
  return Array.from(new Set(relevant.map((s) => s.subject_id!).filter(Boolean)));
}

export function allowedCohortIds(ctx: TeachingScopeContext, programId?: string | null): string[] | null {
  if (!ctx.isScoped) return null;
  const relevant = ctx.scopes.filter((s) => !programId || s.program_id === programId);
  if (relevant.some((s) => !s.cohort_id)) return null; // null means all sections in that class
  return Array.from(new Set(relevant.map((s) => s.cohort_id!).filter(Boolean)));
}

/**
 * Builds a strict (program_id, cohort_id) SQL filter for student/attendance queries
 * so section-scoped Class Teachers never see other sections of the same class.
 */
export function buildStudentScopeSql(
  ctx: TeachingScopeContext,
  capability: ScopeCapability,
  alias = 's',
): { sql: string; params: unknown[] } {
  if (!ctx.isScoped) return { sql: '', params: [] };
  const matching = ctx.scopes.filter((s) => scopeMatchesCapability(s, capability));
  if (matching.length === 0) return { sql: ' AND 1 = 0', params: [] };

  const orParts: string[] = [];
  const params: unknown[] = [];
  for (const s of matching) {
    if (s.cohort_id) {
      orParts.push(`(${alias}.program_id = ? AND ${alias}.cohort_id = ?)`);
      params.push(s.program_id, s.cohort_id);
    } else {
      orParts.push(`(${alias}.program_id = ?)`);
      params.push(s.program_id);
    }
  }
  return { sql: ` AND (${orParts.join(' OR ')})`, params };
}

/**
 * Throws 403 ForbiddenError if a class-scoped user tries to access an unassigned class, section, or subject.
 */
export function assertProgramAccess(
  ctx: TeachingScopeContext,
  programId: string | null | undefined,
  capability: ScopeCapability,
  options?: { cohortId?: string | null; subjectId?: string | null },
): void {
  if (!ctx.isScoped) return;
  if (!programId) {
    throw new ForbiddenError('You can only perform this action for your assigned classes.');
  }

  const cohortId = options?.cohortId || null;
  const subjectId = options?.subjectId || null;

  const matched = ctx.scopes.some((s) => {
    if (s.program_id !== programId) return false;
    if (!scopeMatchesCapability(s, capability)) return false;
    if (s.cohort_id && cohortId && s.cohort_id !== cohortId) return false;
    if (s.cohort_id && !cohortId && capability !== 'students_view' && capability !== 'calendar') return false;
    if (capability === 'notes' && s.subject_id) {
      if (!subjectId || s.subject_id !== subjectId) return false;
    }
    return true;
  });

  if (!matched) {
    throw new ForbiddenError('Access restricted to your assigned classes, sections, and subjects.');
  }
}

/**
 * Verifies that a student belongs to a class/section in the teacher's teaching scope.
 */
export async function assertStudentInScope(
  db: DbClient,
  ctx: TeachingScopeContext,
  organizationId: string,
  studentId: string,
  capability: ScopeCapability,
): Promise<void> {
  if (!ctx.isScoped) return;
  const stu = await db.queryOne<{ program_id: string | null; cohort_id: string | null }>(
    'SELECT program_id, cohort_id FROM students WHERE id = $1 AND organization_id = $2',
    [studentId, organizationId],
  );
  if (!stu) return; // NotFoundError handled by caller
  assertProgramAccess(ctx, stu.program_id, capability, { cohortId: stu.cohort_id });
}
