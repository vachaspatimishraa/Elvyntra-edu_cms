import type { UserRole } from '../types/express.js';

export interface PermissionDefinition {
  id: string;
  module: string;
  label: string;
}

export interface ModuleDefinition {
  id: string;
  title: string;
  description: string;
}

export const EDU_MODULES: ModuleDefinition[] = [
  { id: 'leads', title: 'Leads CRM', description: 'Prospective inquiries, counseling & follow-up calls' },
  { id: 'admissions', title: 'Admissions', description: 'Applications, approvals & student enrollment' },
  { id: 'academics', title: 'Academics', description: 'Classes/Courses, sections/semesters, subjects & exams' },
  { id: 'students', title: 'Students & Docs', description: 'Student profiles, guardians & document verification' },
  { id: 'fees', title: 'Fees & Receipts', description: 'Fee structures, invoices, payments & defaulters' },
  { id: 'hr', title: 'HR, Employees & Payroll', description: 'Employees, employee docs, attendance, leaves & payroll' },
  { id: 'org_settings', title: 'Users & Access', description: 'Manage staff accounts & module permissions' },
];

export const EDU_PERMISSIONS: PermissionDefinition[] = [
  // Leads CRM
  { id: 'leads.view', module: 'leads', label: 'View Leads & Follow-ups' },
  { id: 'leads.manage', module: 'leads', label: 'Create, Edit & Log Follow-ups' },
  { id: 'leads.promote', module: 'leads', label: 'Send Lead to Admissions' },
  // Admissions
  { id: 'admissions.view', module: 'admissions', label: 'View Admission Applications' },
  { id: 'admissions.manage', module: 'admissions', label: 'Approve & Manage Applications' },
  { id: 'admissions.convert', module: 'admissions', label: 'Enroll Applicant as Student' },
  // Academics & Exams
  { id: 'academics.view', module: 'academics', label: 'View Classes/Courses & Subjects' },
  { id: 'academics.manage', module: 'academics', label: 'Manage Programs, Cohorts & Subjects' },
  { id: 'exams.view', module: 'academics', label: 'View Exams, Exam Timetable & Admit Cards' },
  { id: 'exams.manage', module: 'academics', label: 'Create & Manage Exams and Exam Timetable' },
  { id: 'admit_cards.manage', module: 'academics', label: 'Generate & Manage Student Admit Cards' },
  { id: 'calendar.view', module: 'academics', label: 'View Academic Calendar Events & PDF' },
  { id: 'calendar.manage', module: 'academics', label: 'Create & Manage Academic Calendar' },
  { id: 'classwork.view', module: 'academics', label: 'View Homework, Classwork & Study Notes' },
  { id: 'classwork.manage', module: 'academics', label: 'Post & Manage Homework, Classwork & Study Notes' },
  // Students & Docs
  { id: 'students.view', module: 'students', label: 'View Students' },
  { id: 'students.manage', module: 'students', label: 'Add, Edit & Delete Students' },
  { id: 'students.documents.view', module: 'students', label: 'View Student Documents' },
  { id: 'students.documents.manage', module: 'students', label: 'Upload Student Documents' },
  { id: 'students.documents.verify', module: 'students', label: 'Verify / Reject / Delete Student Docs' },
  // Fees
  { id: 'fees.view', module: 'fees', label: 'View Fee Invoices & Defaulters' },
  { id: 'fees.structures.manage', module: 'fees', label: 'Manage Fee Heads & Structures' },
  { id: 'fees.invoices.manage', module: 'fees', label: 'Generate Fee Invoices' },
  { id: 'fees.payments.collect', module: 'fees', label: 'Collect Fee Payments & Receipts' },
  { id: 'fees.reminders.send', module: 'fees', label: 'Send Fee Due Reminders' },
  // HR, Employees, Attendance, Leaves & Payroll
  { id: 'employees.view', module: 'hr', label: 'View Employees' },
  { id: 'employees.manage', module: 'hr', label: 'Add, Edit & Delete Employees' },
  { id: 'employees.documents.view', module: 'hr', label: 'View Employee Documents' },
  { id: 'employees.documents.manage', module: 'hr', label: 'Upload Employee Documents' },
  { id: 'employees.documents.verify', module: 'hr', label: 'Verify / Reject / Delete Employee Docs' },
  { id: 'attendance.students.view', module: 'hr', label: 'View Student Attendance' },
  { id: 'attendance.students.mark', module: 'hr', label: 'Mark Student Attendance' },
  { id: 'attendance.employees.view', module: 'hr', label: 'View Employee Attendance' },
  { id: 'attendance.employees.manage', module: 'hr', label: 'Manage Employee Attendance' },
  { id: 'leaves.view', module: 'hr', label: 'View Leave Requests' },
  { id: 'leaves.apply', module: 'hr', label: 'Apply for Leave' },
  { id: 'leaves.approve', module: 'hr', label: 'Approve / Reject Leaves' },
  { id: 'payroll.view', module: 'hr', label: 'View Payroll & Payslips' },
  { id: 'payroll.salary.manage', module: 'hr', label: 'Configure Salary Structures' },
  { id: 'payroll.run', module: 'hr', label: 'Run Monthly Payroll & Mark Paid' },
  // User Access
  { id: 'users.manage', module: 'org_settings', label: 'Manage Users & Module Permissions' },
];

const PERM_TO_MODULE = new Map<string, string>(EDU_PERMISSIONS.map((p) => [p.id, p.module]));

export const ALL_MODULE_IDS = EDU_MODULES.map((m) => m.id);
export const ALL_PERMISSION_IDS = EDU_PERMISSIONS.map((p) => p.id);

export const ROLE_PRESETS: Record<string, { label: string; modules: string[]; permissions: string[] }> = {
  org_admin: {
    label: 'Full Organization Admin',
    modules: ALL_MODULE_IDS,
    permissions: ALL_PERMISSION_IDS,
  },
  hr_manager: {
    label: 'HR Manager (Employees, Docs, Attendance, Leaves & Payroll)',
    modules: ['academics', 'students', 'hr'],
    permissions: [
      'academics.view',
      'students.view',
      'employees.view',
      'employees.manage',
      'employees.documents.view',
      'employees.documents.manage',
      'employees.documents.verify',
      'attendance.employees.view',
      'attendance.employees.manage',
      'leaves.view',
      'leaves.apply',
      'leaves.approve',
      'payroll.view',
      'payroll.salary.manage',
      'payroll.run',
    ],
  },
  accountant: {
    label: 'Accountant (Fees, Receipts & Payroll Totals)',
    modules: ['admissions', 'academics', 'students', 'fees', 'hr'],
    permissions: [
      'admissions.view',
      'academics.view',
      'students.view',
      'students.documents.view',
      'students.documents.manage',
      'fees.view',
      'fees.structures.manage',
      'fees.invoices.manage',
      'fees.payments.collect',
      'fees.reminders.send',
      'employees.view',
      'payroll.view',
      'leaves.apply',
    ],
  },
  student: {
    label: 'Student',
    modules: ['student_portal'],
    permissions: ['student_portal.access'],
  },
  teacher: {
    label: 'Teacher / Faculty',
    modules: ['academics', 'students', 'hr'],
    permissions: [
      'academics.view',
      'calendar.view',
      'classwork.view',
      'classwork.manage',
      'students.view',
      'attendance.students.view',
      'attendance.students.mark',
      'attendance.employees.view',
      'leaves.view',
      'leaves.apply',
    ],
  },
  admissions_counselor: {
    label: 'Leads & Admissions Counselor',
    modules: ['leads', 'admissions', 'academics', 'students'],
    permissions: [
      'leads.view',
      'leads.manage',
      'leads.promote',
      'admissions.view',
      'admissions.manage',
      'admissions.convert',
      'academics.view',
      'students.view',
      'students.manage',
      'students.documents.view',
      'students.documents.manage',
    ],
  },
  staff: {
    label: 'Custom Access Staff',
    modules: [],
    permissions: [],
  },
};

export const ASSIGNABLE_ROLE_PRESETS = Object.fromEntries(
  Object.entries(ROLE_PRESETS).filter(([roleId]) => roleId !== 'teacher' && roleId !== 'student'),
);

export function isAdminRole(role: UserRole): boolean {
  return role === 'super_admin' || role === 'org_admin';
}

export function sanitizeModulesAndPermissions(
  modules: string[],
  permissions: string[],
): { modules: string[]; permissions: string[] } {
  const validModules = new Set(modules.filter((m) => ALL_MODULE_IDS.includes(m)));
  const validPermissions = permissions.filter((p) => {
    const owner = PERM_TO_MODULE.get(p);
    return owner !== undefined && validModules.has(owner);
  });
  return {
    modules: Array.from(validModules),
    permissions: Array.from(new Set(validPermissions)),
  };
}

export function resolveEffectiveAccess(
  role: UserRole,
  storedModulesJson?: string | null,
  storedPermissionsJson?: string | null,
): { modules: string[]; permissions: string[] } {
  if (role === 'student') {
    return { modules: ['student_portal'], permissions: ['student_portal.access'] };
  }
  if (isAdminRole(role)) {
    return { modules: [...ALL_MODULE_IDS], permissions: [...ALL_PERMISSION_IDS] };
  }

  let parsedModules: string[] = [];
  let parsedPerms: string[] = [];
  try {
    if (storedModulesJson) parsedModules = JSON.parse(storedModulesJson) as string[];
  } catch {
    parsedModules = [];
  }
  try {
    if (storedPermissionsJson) parsedPerms = JSON.parse(storedPermissionsJson) as string[];
  } catch {
    parsedPerms = [];
  }

  if (storedModulesJson == null && storedPermissionsJson == null) {
    const preset = ROLE_PRESETS[role] || ROLE_PRESETS.staff;
    return { modules: [...preset.modules], permissions: [...preset.permissions] };
  }

  return sanitizeModulesAndPermissions(parsedModules, parsedPerms);
}

export function userHasPermission(
  user: { role: UserRole; modules: string[]; permissions: string[] },
  permission: string,
): boolean {
  if (user.role === 'student') {
    return permission === 'student_portal.access';
  }
  if (isAdminRole(user.role)) {
    return ALL_PERMISSION_IDS.includes(permission);
  }
  const owner = PERM_TO_MODULE.get(permission);
  if (!owner || !user.modules.includes(owner)) {
    return false;
  }
  return user.permissions.includes(permission);
}
