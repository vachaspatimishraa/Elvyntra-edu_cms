import 'package:flutter/material.dart';
import '../branding/institution_vocabulary.dart';
import '../config/app_config.dart';
import '../config/brand_config.g.dart';
import '../theme/app_theme.dart';
import '../../shared/widgets/pdf_generators.dart';
import 'edu_permissions.dart';

class VendorBranding {
  final String companyName;
  final String productName;
  final String shortName;
  final bool showPoweredBy;
  final String poweredByText;

  const VendorBranding({
    required this.companyName,
    required this.productName,
    required this.shortName,
    required this.showPoweredBy,
    required this.poweredByText,
  });

  factory VendorBranding.defaults() => VendorBranding(
        companyName: BrandConfig.companyName,
        productName: AppConfig.baseAppName,
        shortName: BrandConfig.shortName,
        showPoweredBy: BrandConfig.showPoweredBy,
        poweredByText: BrandConfig.poweredByText,
      );

  factory VendorBranding.fromJson(Map<String, dynamic>? json) {
    if (json == null) return VendorBranding.defaults();
    return VendorBranding(
      companyName: json['companyName']?.toString() ?? BrandConfig.companyName,
      productName: json['productName']?.toString() ?? AppConfig.baseAppName,
      shortName: json['shortName']?.toString() ?? BrandConfig.shortName,
      showPoweredBy: json['showPoweredBy'] is bool
          ? json['showPoweredBy'] as bool
          : BrandConfig.showPoweredBy,
      poweredByText: json['poweredByText']?.toString() ?? BrandConfig.poweredByText,
    );
  }
}

class TenantBranding {
  final String id;
  final String code;
  final String name;
  final String crmTitle;
  final String shortName;
  final String institutionType;
  final String? affiliationBoard;
  final String? customDomain;
  final String? logoUrl;
  final String? studentAppName;
  final String? studentAppLogoUrl;
  final Color primaryColor;
  final Color accentColor;
  final String? receiptFooter;
  final bool showVendorBranding;
  final String? email;
  final String? phone;
  final String? address;
  final String status;

  const TenantBranding({
    required this.id,
    required this.code,
    required this.name,
    required this.crmTitle,
    required this.shortName,
    required this.institutionType,
    this.affiliationBoard,
    this.customDomain,
    this.logoUrl,
    this.studentAppName,
    this.studentAppLogoUrl,
    required this.primaryColor,
    required this.accentColor,
    this.receiptFooter,
    required this.showVendorBranding,
    this.email,
    this.phone,
    this.address,
    this.status = 'active',
  });

  factory TenantBranding.fromJson(Map<String, dynamic> json) {
    return TenantBranding(
      id: json['id']?.toString() ?? '',
      code: json['code']?.toString() ?? '',
      name: json['name']?.toString() ?? AppConfig.baseAppName,
      crmTitle: json['crmTitle']?.toString() ?? json['crm_title']?.toString() ?? AppConfig.baseAppName,
      shortName: json['shortName']?.toString() ?? json['short_name']?.toString() ?? '',
      institutionType: json['institutionType']?.toString() ?? json['institution_type']?.toString() ?? 'school',
      affiliationBoard: json['affiliationBoard']?.toString(),
      customDomain: json['customDomain']?.toString(),
      logoUrl: json['logoUrl']?.toString(),
      studentAppName: json['studentAppName']?.toString() ?? json['student_app_name']?.toString(),
      studentAppLogoUrl: json['studentAppLogoUrl']?.toString(),
      primaryColor: AppTheme.parseHex(
        json['primaryColor']?.toString(),
        fallback: const Color(BrandConfig.primaryColorHex),
      ),
      accentColor: AppTheme.parseHex(
        json['accentColor']?.toString(),
        fallback: const Color(BrandConfig.accentColorHex),
      ),
      receiptFooter: json['receiptFooter']?.toString(),
      showVendorBranding: json['showVendorBranding'] is bool
          ? json['showVendorBranding'] as bool
          : (json['show_vendor_branding'] ?? 1) == 1,
      email: json['email']?.toString(),
      phone: json['phone']?.toString(),
      address: json['address']?.toString(),
      status: json['status']?.toString() ?? 'active',
    );
  }

  InstitutionVocabulary get vocab => InstitutionVocabulary(institutionType);
}

class TeachingScopeModel {
  final String id;
  final String programId;
  final String? cohortId;
  final String? subjectId;
  final bool canManageStudents;
  final bool canMarkAttendance;
  final bool canPostNotes;
  final bool isClassTeacher;
  final String? programName;
  final String? cohortName;
  final String? subjectName;

  const TeachingScopeModel({
    this.id = '',
    required this.programId,
    this.cohortId,
    this.subjectId,
    this.canManageStudents = false,
    this.canMarkAttendance = false,
    this.canPostNotes = false,
    this.isClassTeacher = false,
    this.programName,
    this.cohortName,
    this.subjectName,
  });

  String get displayLabel {
    final parts = <String>[
      programName ?? 'Class',
      if (cohortName != null && cohortName!.isNotEmpty) cohortName!,
      if (subjectName != null && subjectName!.isNotEmpty) subjectName!,
    ];
    return parts.join(' • ');
  }

  factory TeachingScopeModel.fromJson(Map<String, dynamic> json) {
    final isCT = json['isClassTeacher'] == true || json['is_class_teacher'] == 1;
    return TeachingScopeModel(
      id: json['id']?.toString() ?? '',
      programId: json['programId']?.toString() ?? json['program_id']?.toString() ?? '',
      cohortId: json['cohortId']?.toString() ?? json['cohort_id']?.toString(),
      subjectId: json['subjectId']?.toString() ?? json['subject_id']?.toString(),
      canManageStudents: isCT || json['canManageStudents'] == true || json['can_manage_students'] == 1,
      canMarkAttendance: isCT || json['canMarkAttendance'] == true || json['can_mark_attendance'] == 1,
      canPostNotes: isCT || json['canPostNotes'] == true || json['can_post_notes'] == 1,
      isClassTeacher: isCT,
      programName: json['programName']?.toString() ?? json['program_name']?.toString(),
      cohortName: json['cohortName']?.toString() ?? json['cohort_name']?.toString(),
      subjectName: json['subjectName']?.toString() ?? json['subject_name']?.toString(),
    );
  }

  Map<String, dynamic> toPayload() => {
        'programId': programId,
        if (cohortId != null && cohortId!.isNotEmpty) 'cohortId': cohortId,
        if (subjectId != null && subjectId!.isNotEmpty) 'subjectId': subjectId,
        'canManageStudents': canManageStudents,
        'canMarkAttendance': canMarkAttendance,
        'canPostNotes': canPostNotes,
        'isClassTeacher': isClassTeacher,
      };
}

class UserModel {
  final String id;
  final String? organizationId;
  final String? branchId;
  final String email;
  final String fullName;
  final String role;
  final Set<String> modules;
  final Set<String> permissions;
  final String? phone;
  final bool mustChangePassword;
  final bool isClassScoped;
  final List<TeachingScopeModel> teachingScopes;

  const UserModel({
    required this.id,
    this.organizationId,
    this.branchId,
    required this.email,
    required this.fullName,
    required this.role,
    this.modules = const {},
    this.permissions = const {},
    this.phone,
    this.mustChangePassword = false,
    this.isClassScoped = false,
    this.teachingScopes = const [],
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final rawRole = json['role']?.toString() ?? 'staff';
    final hasExplicitMods = json['modules'] != null;
    final hasExplicitPerms = json['permissions'] != null;
    final rawMods = ((json['modules'] as List?) ?? []).map((e) => e.toString()).toSet();
    final rawPerms = ((json['permissions'] as List?) ?? []).map((e) => e.toString()).toSet();

    // Only derive from preset when the payload omitted explicit arrays (e.g., unit tests);
    // honor intentional empty [] arrays returned by the backend.
    Set<String> resolvedMods = rawMods;
    Set<String> resolvedPerms = rawPerms;
    if (!hasExplicitMods && !hasExplicitPerms) {
      if (rawRole == 'super_admin' || rawRole == 'org_admin') {
        resolvedMods = EduModule.values.map((m) => m.id).toSet();
        resolvedPerms = EduPermissions.catalog.map((p) => p.id).toSet();
      } else {
        final preset = kRolePresets.where((p) => p.roleId == rawRole).firstOrNull;
        if (preset != null) {
          resolvedMods = preset.modules;
          resolvedPerms = preset.permissions;
        }
      }
    }

    return UserModel(
      id: json['id']?.toString() ?? '',
      organizationId: json['organizationId']?.toString(),
      branchId: json['branchId']?.toString(),
      email: json['email']?.toString() ?? '',
      fullName: json['fullName']?.toString() ?? '',
      role: rawRole,
      modules: resolvedMods,
      permissions: resolvedPerms,
      phone: json['phone']?.toString(),
      mustChangePassword: json['mustChangePassword'] == true,
      isClassScoped: json['isClassScoped'] == true,
      teachingScopes: ((json['teachingScopes'] as List?) ?? [])
          .whereType<Map<String, dynamic>>()
          .map(TeachingScopeModel.fromJson)
          .toList(),
    );
  }

  bool get isSuperAdmin => role == 'super_admin';
  bool get isOrgAdmin => role == 'org_admin';
  bool get isAdmin => isSuperAdmin || isOrgAdmin;
  bool get isAccountant => role == 'accountant';
  bool get isHrManager => role == 'hr_manager';
  bool get isTeacher => role == 'teacher';
  bool get isStudent => role == 'student';

  bool hasModule(EduModule module) => AccessPolicy.canAccessModule(this, module);
  bool hasPermission(String permission) => AccessPolicy.hasPermission(this, permission);

  bool get canManageUsers => isAdmin || hasPermission(EduPermissions.usersManage);
  bool get canManageOrgs => isSuperAdmin;
  bool get canManageAcademics => hasPermission(EduPermissions.academicsManage);
  bool get canViewAcademics =>
      hasPermission(EduPermissions.academicsView) || canManageAcademics;
  bool get canManageCalendar => hasPermission(EduPermissions.calendarManage) || canManageAcademics;
  bool get canViewCalendar =>
      hasPermission(EduPermissions.calendarView) || canManageCalendar || canViewAcademics;
  bool get canManageClasswork => hasPermission(EduPermissions.classworkManage) || canManageAcademics;
  bool get canViewClasswork =>
      hasPermission(EduPermissions.classworkView) || canManageClasswork || canViewAcademics;
  bool get canManageExams => hasPermission(EduPermissions.examsManage);
  bool get canManageAdmitCards => hasPermission(EduPermissions.admitCardsManage) || canManageExams;
  bool get canViewExams =>
      hasPermission(EduPermissions.examsView) || canManageExams || canManageAdmitCards || canViewAcademics;
  bool get canManageLeads => hasPermission(EduPermissions.leadsManage);
  bool get canPromoteLeads => hasPermission(EduPermissions.leadsPromote) || canManageLeads;
  bool get canViewLeads => hasPermission(EduPermissions.leadsView) || canManageLeads || canPromoteLeads;
  bool get canManageAdmissions => hasPermission(EduPermissions.admissionsManage);
  bool get canConvertAdmissions => hasPermission(EduPermissions.admissionsConvert) || canManageAdmissions;
  bool get canViewAdmissions =>
      hasPermission(EduPermissions.admissionsView) || canManageAdmissions || canConvertAdmissions;
  bool get canManageStudents => hasPermission(EduPermissions.studentsManage);
  bool get canManageStudentDocs => hasPermission(EduPermissions.studentsDocsManage);
  bool get canVerifyStudentDocs => hasPermission(EduPermissions.studentsDocsVerify);
  bool get canViewStudents =>
      hasPermission(EduPermissions.studentsView) ||
      canManageStudents ||
      hasPermission(EduPermissions.studentsDocsView) ||
      canManageStudentDocs ||
      canVerifyStudentDocs;
  bool get canManageFeeStructures => hasPermission(EduPermissions.feesStructuresManage);
  bool get canManageInvoices => hasPermission(EduPermissions.feesInvoicesManage);
  bool get canCollectFees => hasPermission(EduPermissions.feesPaymentsCollect);
  bool get canSendFeeReminders => hasPermission(EduPermissions.feesRemindersSend);
  bool get canViewFees =>
      hasPermission(EduPermissions.feesView) ||
      canManageFeeStructures ||
      canManageInvoices ||
      canCollectFees ||
      canSendFeeReminders;
  bool get canManageFees => canManageFeeStructures || canManageInvoices || canCollectFees;
  bool get canManageEmployees => hasPermission(EduPermissions.employeesManage);
  bool get canManageEmployeeDocs => hasPermission(EduPermissions.employeesDocsManage);
  bool get canVerifyEmployeeDocs => hasPermission(EduPermissions.employeesDocsVerify);
  bool get canViewEmployees =>
      hasPermission(EduPermissions.employeesView) ||
      canManageEmployees ||
      hasPermission(EduPermissions.employeesDocsView) ||
      canManageEmployeeDocs ||
      canVerifyEmployeeDocs;
  bool get canMarkStudentAttendance => hasPermission(EduPermissions.attendanceStudentsMark);
  bool get canViewStudentAttendance =>
      hasPermission(EduPermissions.attendanceStudentsView) || canMarkStudentAttendance;
  bool get canManageEmployeeAttendance => hasPermission(EduPermissions.attendanceEmployeesManage);
  bool get canViewEmployeeAttendance =>
      hasPermission(EduPermissions.attendanceEmployeesView) || canManageEmployeeAttendance;
  bool get canViewAttendance => canViewStudentAttendance || canViewEmployeeAttendance;
  bool get canViewLeaves =>
      hasPermission(EduPermissions.leavesView) ||
      hasPermission(EduPermissions.leavesApply) ||
      hasPermission(EduPermissions.leavesApprove);
  bool get canApproveLeaves => hasPermission(EduPermissions.leavesApprove);
  bool get canManageHr =>
      hasPermission(EduPermissions.leavesApprove) || hasPermission(EduPermissions.payrollRun);
  bool get canManageSalary => hasPermission(EduPermissions.payrollSalaryManage);
  bool get canViewPayroll =>
      hasPermission(EduPermissions.payrollView) || canManageSalary || hasPermission(EduPermissions.payrollRun);
  bool get canViewDocsDashboard =>
      hasPermission(EduPermissions.studentsDocsView) ||
      canManageStudentDocs ||
      canVerifyStudentDocs ||
      hasPermission(EduPermissions.employeesDocsView) ||
      canManageEmployeeDocs ||
      canVerifyEmployeeDocs;
  bool get canAccessHrScreen => canViewPayroll || canViewLeaves;
}

class AuthState {
  final bool initialized;
  final bool loading;
  final String? token;
  final UserModel? user;
  final TenantBranding? activeOrg;
  final VendorBranding vendor;
  final List<TenantBranding> organizations;
  final List<Map<String, dynamic>> branches;
  final List<Map<String, dynamic>> sessions;
  final Map<String, dynamic>? studentProfile;
  final Map<String, dynamic>? employeeProfile;
  final bool isClassScoped;
  final List<TeachingScopeModel> teachingScopes;
  final String? error;

  const AuthState({
    this.initialized = false,
    this.loading = false,
    this.token,
    this.user,
    this.activeOrg,
    required this.vendor,
    this.organizations = const [],
    this.branches = const [],
    this.sessions = const [],
    this.studentProfile,
    this.employeeProfile,
    this.isClassScoped = false,
    this.teachingScopes = const [],
    this.error,
    this.hasCachedSession = false,
  });

  final bool hasCachedSession;

  bool get isAuthenticated => token != null && token!.isNotEmpty && user != null;
  bool get isStudentSession => user?.isStudent == true;

  String get effectiveTitle {
    if (AppConfig.overrideAppTitle.isNotEmpty) return AppConfig.overrideAppTitle;
    if (activeOrg != null && activeOrg!.crmTitle.isNotEmpty) return activeOrg!.crmTitle;
    return vendor.productName;
  }

  Color get effectivePrimaryColor =>
      activeOrg?.primaryColor ?? const Color(BrandConfig.primaryColorHex);

  Color get effectiveAccentColor =>
      activeOrg?.accentColor ?? const Color(BrandConfig.accentColorHex);

  bool get shouldShowVendorFooter =>
      vendor.showPoweredBy && (activeOrg?.showVendorBranding ?? true);

  InstitutionVocabulary get vocab =>
      activeOrg?.vocab ?? const InstitutionVocabulary('school');

  String? get activeSessionId {
    for (final s in sessions) {
      if (s['is_active'] == 1) return s['id']?.toString();
    }
    return sessions.isNotEmpty ? sessions.first['id']?.toString() : null;
  }

  String get activeSessionName {
    for (final s in sessions) {
      if (s['is_active'] == 1) return s['name']?.toString() ?? '';
    }
    return sessions.isNotEmpty ? sessions.first['name']?.toString() ?? '' : '';
  }

  PdfBrandingHeader get pdfHeader => PdfBrandingHeader(
        institutionName: activeOrg?.name ?? effectiveTitle,
        crmTitle: effectiveTitle,
        address: activeOrg?.address,
        phone: activeOrg?.phone,
        affiliationBoard: activeOrg?.affiliationBoard,
        receiptFooter: activeOrg?.receiptFooter,
        showVendorBranding: shouldShowVendorFooter,
        poweredByText: vendor.poweredByText,
      );

  AuthState copyWith({
    bool? initialized,
    bool? loading,
    String? token,
    UserModel? user,
    TenantBranding? activeOrg,
    VendorBranding? vendor,
    List<TenantBranding>? organizations,
    List<Map<String, dynamic>>? branches,
    List<Map<String, dynamic>>? sessions,
    Map<String, dynamic>? studentProfile,
    Map<String, dynamic>? employeeProfile,
    bool? isClassScoped,
    List<TeachingScopeModel>? teachingScopes,
    String? error,
    bool? hasCachedSession,
    bool clearSession = false,
  }) {
    if (clearSession) {
      return AuthState(
        initialized: initialized ?? this.initialized,
        loading: loading ?? false,
        token: null,
        user: null,
        activeOrg: activeOrg,
        vendor: vendor ?? this.vendor,
        organizations: const [],
        branches: const [],
        sessions: const [],
        studentProfile: null,
        employeeProfile: null,
        isClassScoped: false,
        teachingScopes: const [],
        error: error,
        hasCachedSession: false,
      );
    }
    return AuthState(
      initialized: initialized ?? this.initialized,
      loading: loading ?? this.loading,
      token: token ?? this.token,
      user: user ?? this.user,
      activeOrg: activeOrg ?? this.activeOrg,
      vendor: vendor ?? this.vendor,
      organizations: organizations ?? this.organizations,
      branches: branches ?? this.branches,
      sessions: sessions ?? this.sessions,
      studentProfile: studentProfile ?? this.studentProfile,
      employeeProfile: employeeProfile ?? this.employeeProfile,
      isClassScoped: isClassScoped ?? this.isClassScoped,
      teachingScopes: teachingScopes ?? this.teachingScopes,
      error: error,
      hasCachedSession: hasCachedSession ?? this.hasCachedSession,
    );
  }
}
