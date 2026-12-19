export type UserRole =
  | 'super_admin'
  | 'org_admin'
  | 'accountant'
  | 'hr_manager'
  | 'teacher'
  | 'admissions_counselor'
  | 'staff'
  | 'student';

export interface AuthUser {
  id: string;
  organizationId: string | null;
  branchId: string | null;
  email: string;
  fullName: string;
  role: UserRole;
  modules: string[];
  permissions: string[];
}

declare global {
  namespace Express {
    interface Request {
      user?: AuthUser;
      tenantId?: string;
      requestId?: string;
    }
  }
}

export {};
