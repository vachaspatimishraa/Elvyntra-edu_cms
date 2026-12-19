import 'auth_models.dart';

enum EduModule {
  leads('leads', 'Leads CRM', 'Prospective inquiries, counseling & follow-up calls'),
  admissions('admissions', 'Admissions', 'Applications, approvals & student enrollment'),
  academics('academics', 'Academics', 'Classes/Courses, sections/semesters & subjects'),
  students('students', 'Students & Docs', 'Student directory, guardians & document verification'),
  fees('fees', 'Fees & Receipts', 'Fee structures, invoices, payments & defaulters'),
  hr('hr', 'HR, Employees, Attendance & Payroll', 'Employees, employee docs, attendance, leaves & payroll'),
  orgSettings('org_settings', 'Users & Access', 'Manage staff accounts & module permissions');

  final String id;
  final String title;
  final String subtitle;
  const EduModule(this.id, this.title, this.subtitle);

  static EduModule? fromId(String id) {
    for (final m in EduModule.values) {
      if (m.id == id) return m;
    }
    return null;
  }
}

class EduPermissionDef {
  final String id;
  final EduModule module;
  final String label;
  const EduPermissionDef(this.id, this.module, this.label);
}

abstract final class EduPermissions {
  // Leads CRM
  static const String leadsView = 'leads.view';
  static const String leadsManage = 'leads.manage';
  static const String leadsPromote = 'leads.promote';

  // Admissions
  static const String admissionsView = 'admissions.view';
  static const String admissionsManage = 'admissions.manage';
  static const String admissionsConvert = 'admissions.convert';

  // Academics & Exams
  static const String academicsView = 'academics.view';
  static const String academicsManage = 'academics.manage';
  static const String examsView = 'exams.view';
  static const String examsManage = 'exams.manage';
  static const String admitCardsManage = 'admit_cards.manage';
  static const String calendarView = 'calendar.view';
  static const String calendarManage = 'calendar.manage';
  static const String classworkView = 'classwork.view';
  static const String classworkManage = 'classwork.manage';

  // Students & Docs
  static const String studentsView = 'students.view';
  static const String studentsManage = 'students.manage';
  static const String studentsDocsView = 'students.documents.view';
  static const String studentsDocsManage = 'students.documents.manage';
  static const String studentsDocsVerify = 'students.documents.verify';

  // Fees
  static const String feesView = 'fees.view';
  static const String feesStructuresManage = 'fees.structures.manage';
  static const String feesInvoicesManage = 'fees.invoices.manage';
  static const String feesPaymentsCollect = 'fees.payments.collect';
  static const String feesRemindersSend = 'fees.reminders.send';

  // HR, Employees, Attendance, Leaves & Payroll
  static const String employeesView = 'employees.view';
  static const String employeesManage = 'employees.manage';
  static const String employeesDocsView = 'employees.documents.view';
  static const String employeesDocsManage = 'employees.documents.manage';
  static const String employeesDocsVerify = 'employees.documents.verify';
  static const String attendanceStudentsView = 'attendance.students.view';
  static const String attendanceStudentsMark = 'attendance.students.mark';
  static const String attendanceEmployeesView = 'attendance.employees.view';
  static const String attendanceEmployeesManage = 'attendance.employees.manage';
  static const String leavesView = 'leaves.view';
  static const String leavesApply = 'leaves.apply';
  static const String leavesApprove = 'leaves.approve';
  static const String payrollView = 'payroll.view';
  static const String payrollSalaryManage = 'payroll.salary.manage';
  static const String payrollRun = 'payroll.run';

  // Org Settings & Users
  static const String orgBrandingManage = 'org.branding.manage';
  static const String usersManage = 'users.manage';

  static const List<EduPermissionDef> catalog = [
    EduPermissionDef(leadsView, EduModule.leads, 'View Leads & Follow-ups'),
    EduPermissionDef(leadsManage, EduModule.leads, 'Create, Edit & Log Follow-ups'),
    EduPermissionDef(leadsPromote, EduModule.leads, 'Send Lead to Admissions'),

    EduPermissionDef(admissionsView, EduModule.admissions, 'View Admission Applications'),
    EduPermissionDef(admissionsManage, EduModule.admissions, 'Approve & Manage Applications'),
    EduPermissionDef(admissionsConvert, EduModule.admissions, 'Enroll Applicant as Student'),

    EduPermissionDef(academicsView, EduModule.academics, 'View Classes/Courses & Subjects'),
    EduPermissionDef(academicsManage, EduModule.academics, 'Manage Programs, Sections & Subjects'),
    EduPermissionDef(examsView, EduModule.academics, 'View Exams, Exam Timetable & Admit Cards'),
    EduPermissionDef(examsManage, EduModule.academics, 'Create & Manage Exams and Exam Timetable'),
    EduPermissionDef(admitCardsManage, EduModule.academics, 'Generate & Manage Admit Cards'),
    EduPermissionDef(calendarView, EduModule.academics, 'View Academic Calendar Events & PDF'),
    EduPermissionDef(calendarManage, EduModule.academics, 'Create & Manage Academic Calendar'),
    EduPermissionDef(classworkView, EduModule.academics, 'View Homework, Classwork & Study Notes'),
    EduPermissionDef(classworkManage, EduModule.academics, 'Post & Manage Homework & Notes'),

    EduPermissionDef(studentsView, EduModule.students, 'View Students'),
    EduPermissionDef(studentsManage, EduModule.students, 'Add & Edit Students'),
    EduPermissionDef(studentsDocsView, EduModule.students, 'View Student Documents'),
    EduPermissionDef(studentsDocsManage, EduModule.students, 'Upload Student Documents'),
    EduPermissionDef(studentsDocsVerify, EduModule.students, 'Verify / Delete Student Docs'),

    EduPermissionDef(feesView, EduModule.fees, 'View Invoices & Defaulters'),
    EduPermissionDef(feesStructuresManage, EduModule.fees, 'Manage Fee Structures'),
    EduPermissionDef(feesInvoicesManage, EduModule.fees, 'Generate Invoices'),
    EduPermissionDef(feesPaymentsCollect, EduModule.fees, 'Collect Payments & Receipts'),
    EduPermissionDef(feesRemindersSend, EduModule.fees, 'Send Due Reminders'),

    EduPermissionDef(employeesView, EduModule.hr, 'View Employees'),
    EduPermissionDef(employeesManage, EduModule.hr, 'Add & Edit Employees'),
    EduPermissionDef(employeesDocsView, EduModule.hr, 'View Employee Documents'),
    EduPermissionDef(employeesDocsManage, EduModule.hr, 'Upload Employee Documents'),
    EduPermissionDef(employeesDocsVerify, EduModule.hr, 'Verify / Delete Employee Docs'),
    EduPermissionDef(attendanceStudentsView, EduModule.hr, 'View Student Attendance'),
    EduPermissionDef(attendanceStudentsMark, EduModule.hr, 'Mark Student Attendance'),
    EduPermissionDef(attendanceEmployeesView, EduModule.hr, 'View Employee Attendance'),
    EduPermissionDef(attendanceEmployeesManage, EduModule.hr, 'Manage Employee Attendance'),
    EduPermissionDef(leavesView, EduModule.hr, 'View Leave Requests'),
    EduPermissionDef(leavesApply, EduModule.hr, 'Apply for Leave'),
    EduPermissionDef(leavesApprove, EduModule.hr, 'Approve / Reject Leaves'),
    EduPermissionDef(payrollView, EduModule.hr, 'View Payroll & Payslips'),
    EduPermissionDef(payrollSalaryManage, EduModule.hr, 'Manage Salary Structures'),
    EduPermissionDef(payrollRun, EduModule.hr, 'Run Monthly Payroll & Pay'),

    EduPermissionDef(usersManage, EduModule.orgSettings, 'Manage Users & Module Access'),
  ];

  static final Map<String, EduModule> _moduleByPermission = {
    for (final p in catalog) p.id: p.module,
  };

  static bool isKnown(String permission) => _moduleByPermission.containsKey(permission);
  static EduModule? moduleFor(String permission) => _moduleByPermission[permission];

  static List<EduPermissionDef> permissionsFor(EduModule module) =>
      catalog.where((p) => p.module == module).toList();

  static const Map<String, List<String>> _dependencies = {
    leadsManage: [leadsView],
    leadsPromote: [leadsView],
    admissionsManage: [admissionsView],
    admissionsConvert: [admissionsView],
    academicsManage: [academicsView],
    calendarManage: [calendarView],
    classworkManage: [classworkView],
    studentsManage: [studentsView],
    studentsDocsView: [studentsView],
    studentsDocsManage: [studentsDocsView, studentsView],
    studentsDocsVerify: [studentsDocsView, studentsView],
    feesStructuresManage: [feesView],
    feesInvoicesManage: [feesView],
    feesPaymentsCollect: [feesView],
    feesRemindersSend: [feesView],
    employeesManage: [employeesView],
    employeesDocsView: [employeesView],
    employeesDocsManage: [employeesDocsView, employeesView],
    employeesDocsVerify: [employeesDocsView, employeesView],
    attendanceStudentsMark: [attendanceStudentsView],
    attendanceEmployeesManage: [attendanceEmployeesView],
    leavesApply: [leavesView],
    leavesApprove: [leavesView],
    payrollSalaryManage: [payrollView],
    payrollRun: [payrollView],
  };

  /// Prerequisite permissions automatically enabled when granting [permission].
  static List<String> impliedRequirements(String permission) => _dependencies[permission] ?? const [];

  /// Write/manage permissions that depend on [permission] inside the UI matrix.
  static List<String> dependentsOf(String permission) => _dependencies.entries
      .where((e) => e.value.contains(permission))
      .map((e) => e.key)
      .toList();

  static bool isViewPermission(String permission) => permission.endsWith('.view');

  static List<EduPermissionDef> readOnlyFor(EduModule module) {
    final modPerms = permissionsFor(module);
    final views = modPerms.where((p) => isViewPermission(p.id)).toList();
    return views.isNotEmpty ? views : modPerms;
  }
}

/// Centralized frontend authorization policy modeled on enterprise_crm's AccessPolicy.
abstract final class AccessPolicy {
  static bool canAccessModule(UserModel user, EduModule module) {
    if (user.isAdmin) return true;
    return user.modules.contains(module.id);
  }

  static bool hasPermission(UserModel user, String permission) {
    if (!EduPermissions.isKnown(permission)) return false;
    if (user.isAdmin) return true;
    final owner = EduPermissions.moduleFor(permission);
    if (owner == null || !canAccessModule(user, owner)) return false;
    return user.permissions.contains(permission);
  }
}

class RolePresetDef {
  final String roleId;
  final String label;
  final Set<String> modules;
  final Set<String> permissions;

  const RolePresetDef({
    required this.roleId,
    required this.label,
    required this.modules,
    required this.permissions,
  });
}

final List<RolePresetDef> kRolePresets = [
  RolePresetDef(
    roleId: 'org_admin',
    label: 'Full Organization Admin (All Access)',
    modules: EduModule.values.map((m) => m.id).toSet(),
    permissions: EduPermissions.catalog.map((p) => p.id).toSet(),
  ),
  const RolePresetDef(
    roleId: 'hr_manager',
    label: 'HR Manager (Employees, Docs, Attendance, Leaves & Payroll)',
    modules: {'hr', 'students', 'academics'},
    permissions: {
      EduPermissions.academicsView,
      EduPermissions.studentsView,
      EduPermissions.employeesView,
      EduPermissions.employeesManage,
      EduPermissions.employeesDocsView,
      EduPermissions.employeesDocsManage,
      EduPermissions.employeesDocsVerify,
      EduPermissions.attendanceEmployeesView,
      EduPermissions.attendanceEmployeesManage,
      EduPermissions.leavesView,
      EduPermissions.leavesApply,
      EduPermissions.leavesApprove,
      EduPermissions.payrollView,
      EduPermissions.payrollSalaryManage,
      EduPermissions.payrollRun,
    },
  ),
  const RolePresetDef(
    roleId: 'accountant',
    label: 'Accountant (Fees, Receipts & Payroll View)',
    modules: {'admissions', 'academics', 'students', 'fees', 'hr'},
    permissions: {
      EduPermissions.admissionsView,
      EduPermissions.academicsView,
      EduPermissions.studentsView,
      EduPermissions.studentsDocsView,
      EduPermissions.studentsDocsManage,
      EduPermissions.feesView,
      EduPermissions.feesStructuresManage,
      EduPermissions.feesInvoicesManage,
      EduPermissions.feesPaymentsCollect,
      EduPermissions.feesRemindersSend,
      EduPermissions.employeesView,
      EduPermissions.payrollView,
      EduPermissions.leavesApply,
    },
  ),
  const RolePresetDef(
    roleId: 'admissions_counselor',
    label: 'Leads & Admissions Counselor',
    modules: {'leads', 'admissions', 'academics', 'students'},
    permissions: {
      EduPermissions.leadsView,
      EduPermissions.leadsManage,
      EduPermissions.leadsPromote,
      EduPermissions.admissionsView,
      EduPermissions.admissionsManage,
      EduPermissions.admissionsConvert,
      EduPermissions.academicsView,
      EduPermissions.studentsView,
      EduPermissions.studentsManage,
      EduPermissions.studentsDocsView,
      EduPermissions.studentsDocsManage,
    },
  ),
  const RolePresetDef(
    roleId: 'class_teacher',
    label: 'Class Teacher (Class-Scoped)',
    modules: {'academics', 'students', 'exams', 'hr'},
    permissions: {
      EduPermissions.academicsView,
      EduPermissions.academicsManage,
      EduPermissions.calendarView,
      EduPermissions.calendarManage,
      EduPermissions.classworkView,
      EduPermissions.classworkManage,
      EduPermissions.examsView,
      EduPermissions.examsManage,
      EduPermissions.admitCardsManage,
      EduPermissions.studentsView,
      EduPermissions.studentsManage,
      EduPermissions.attendanceStudentsView,
      EduPermissions.attendanceStudentsMark,
    },
  ),
  const RolePresetDef(
    roleId: 'subject_teacher',
    label: 'Subject Teacher (Notes & Attendance)',
    modules: {'academics', 'hr'},
    permissions: {
      EduPermissions.academicsView,
      EduPermissions.calendarView,
      EduPermissions.classworkView,
      EduPermissions.classworkManage,
      EduPermissions.attendanceStudentsView,
      EduPermissions.attendanceStudentsMark,
    },
  ),
  const RolePresetDef(
    roleId: 'staff',
    label: 'Custom Module Access',
    modules: {},
    permissions: {},
  ),
];
