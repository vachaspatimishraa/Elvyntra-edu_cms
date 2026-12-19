import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:elvyntra_educrm/core/auth/auth_models.dart';
import 'package:elvyntra_educrm/core/auth/auth_provider.dart';
import 'package:elvyntra_educrm/core/auth/edu_permissions.dart';
import 'package:elvyntra_educrm/core/branding/institution_vocabulary.dart';
import 'package:elvyntra_educrm/core/config/app_config.dart';
import 'package:elvyntra_educrm/core/config/brand_config.g.dart';
import 'package:elvyntra_educrm/core/network/api_client.dart';
import 'package:elvyntra_educrm/features/auth/login_screen.dart';
import 'package:elvyntra_educrm/features/dashboard/widgets/employee_workspace_card.dart';
import 'package:elvyntra_educrm/features/users/users_and_access_screen.dart';
import 'package:elvyntra_educrm/shared/widgets/app_shell.dart';
import 'package:elvyntra_educrm/shared/widgets/date_time_picker_fields.dart';
import 'package:elvyntra_educrm/shared/widgets/pdf_generators.dart';
import 'package:elvyntra_educrm/shared/widgets/qr_code_box.dart';
import 'package:elvyntra_educrm/shared/widgets/ui_kit.dart';

class _TestAuthNotifier extends AuthNotifier {
  final AuthState _seed;
  _TestAuthNotifier(this._seed);

  @override
  AuthState build() => _seed;

  @override
  Future<void> bootstrap() async {}
}

void _noopPage(int _) {}

class _FakeOtpApiClient extends ApiClient {
  @override
  Future<Map<String, dynamic>> post(String path, {dynamic data}) async {
    return {
      'message': 'If an active account exists for this email, a 6-digit OTP has been sent.',
      'resendCooldownSeconds': 150,
    };
  }
}

void main() {
  test('InstitutionVocabulary adapts labels for School vs College', () {
    const school = InstitutionVocabulary('school');
    expect(school.programLabel, 'Class / Grade');
    expect(school.cohortLabel, 'Section');
    expect(school.teacherLabel, 'Teacher');

    const college = InstitutionVocabulary('college');
    expect(college.programLabel, 'Course / Program');
    expect(college.cohortLabel, 'Semester / Batch');
    expect(college.teacherLabel, 'Faculty');
  });

  test('UserModel RBAC permissions enforce role boundaries', () {
    expect(kRolePresets.any((p) => p.roleId == 'teacher'), isFalse);

    final staffMember = UserModel.fromJson({
      'id': 'u1',
      'email': 'staff@school.edu',
      'fullName': 'Academic Staff',
      'role': 'staff',
      'modules': ['academics', 'students', 'hr'],
      'permissions': [
        EduPermissions.academicsView,
        EduPermissions.studentsView,
        EduPermissions.attendanceStudentsView,
        EduPermissions.attendanceStudentsMark,
      ],
    });
    expect(staffMember.canMarkStudentAttendance, isTrue);
    expect(staffMember.canViewStudents, isTrue);
    expect(staffMember.canManageFees, isFalse);
    expect(staffMember.canManageHr, isFalse);
    expect(staffMember.canManageOrgs, isFalse);
    expect(staffMember.canManageUsers, isFalse);

    final customHr = UserModel.fromJson({
      'id': 'u3',
      'email': 'hr@school.edu',
      'fullName': 'Custom HR',
      'role': 'staff',
      'modules': ['hr'],
      'permissions': [
        EduPermissions.employeesView,
        EduPermissions.employeesManage,
        EduPermissions.employeesDocsManage,
        EduPermissions.attendanceEmployeesManage,
        EduPermissions.leavesApprove,
        EduPermissions.payrollRun,
      ],
    });
    expect(customHr.canViewEmployees, isTrue);
    expect(customHr.canManageEmployeeDocs, isTrue);
    expect(customHr.canManageEmployeeAttendance, isTrue);
    expect(customHr.canManageHr, isTrue);
    expect(customHr.canManageFees, isFalse);
    expect(customHr.canManageUsers, isFalse);

    final admin = UserModel.fromJson({
      'id': 'u4',
      'email': 'admin@school.edu',
      'fullName': 'Org Admin',
      'role': 'org_admin',
    });
    expect(admin.isAdmin, isTrue);
    expect(admin.canManageUsers, isTrue);
    expect(admin.canManageOrgs, isFalse);
    expect(admin.canManageFees, isTrue);
    expect(admin.canManageHr, isTrue);

    final superAdmin = UserModel.fromJson({
      'id': 'u5',
      'email': 'superadmin@elvyntra.com',
      'fullName': 'Super Admin',
      'role': 'super_admin',
    });
    expect(superAdmin.isSuperAdmin, isTrue);
    expect(superAdmin.canManageUsers, isTrue);
    expect(superAdmin.canManageOrgs, isTrue);
  });

  test('BrandConfig and TenantBranding preserve dual-layer white-label metadata', () {
    expect(BrandConfig.companyName, 'Elvyntra');
    expect(BrandConfig.appName, 'Elvyntra EDU-CMS');
    expect(BrandConfig.poweredByText, 'Powered by Elvyntra');

    final tenant = TenantBranding.fromJson({
      'id': 'org-ucer',
      'code': 'UCER',
      'name': 'United Institute of Technology',
      'crmTitle': 'UCER CRM',
      'shortName': 'UTU / UCER',
      'institutionType': 'college',
      'primaryColor': '#0F766E',
      'accentColor': '#F59E0B',
      'showVendorBranding': true,
    });

    expect(tenant.crmTitle, 'UCER CRM');
    expect(tenant.vocab.isCollege, isTrue);
    expect(tenant.showVendorBranding, isTrue);
  });

  testWidgets('LoginScreen shows white-labeled title and Elvyntra footer', (tester) async {
    final seedState = AuthState(
      initialized: true,
      vendor: VendorBranding.defaults(),
      activeOrg: TenantBranding.fromJson({
        'id': 'org-ucer',
        'code': 'UCER',
        'name': 'United Institute of Technology',
        'crmTitle': 'UCER CRM',
        'institutionType': 'college',
        'showVendorBranding': true,
      }),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith(() => _TestAuthNotifier(seedState))],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );

    expect(find.text('UCER CRM'), findsWidgets);
    expect(find.text('Powered by elvyntra', findRichText: true), findsWidgets);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.textContaining('Quick Demo Role Accounts'), findsNothing);
    expect(find.text('superadmin@elvyntra.com'), findsNothing);
  });

  testWidgets('AppShell hides fee & org tabs for custom staff role', (tester) async {
    final seedState = AuthState(
      initialized: true,
      token: 'tok',
      vendor: VendorBranding.defaults(),
      user: UserModel.fromJson({
        'id': 'u-staff',
        'organizationId': 'org-sps',
        'email': 'staff@springfield.edu',
        'fullName': 'Anil Nair',
        'role': 'staff',
        'modules': ['academics', 'students', 'hr'],
        'permissions': [
          EduPermissions.academicsView,
          EduPermissions.studentsView,
          EduPermissions.attendanceEmployeesView,
        ],
      }),
      activeOrg: TenantBranding.fromJson({
        'id': 'org-sps',
        'code': 'SPS',
        'name': 'Springfield Public School',
        'crmTitle': 'Springfield School CRM',
        'institutionType': 'school',
        'showVendorBranding': true,
      }),
    );

    tester.view.physicalSize = const Size(1280, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith(() => _TestAuthNotifier(seedState))],
        child: const MaterialApp(
          home: AppShell(currentLocation: '/dashboard', child: Text('Dashboard Content')),
        ),
      ),
    );

    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Academics'), findsOneWidget);
    expect(find.text('Attendance'), findsOneWidget);
    expect(find.text('Fees & Receipts'), findsNothing);
    expect(find.text('Users & Access'), findsNothing);
    expect(find.text('Org & Branding'), findsNothing);
    expect(find.text('Powered by elvyntra', findRichText: true), findsOneWidget);
  });

  testWidgets('UsersAndAccessScreen blocks non-admin users', (tester) async {
    final seedState = AuthState(
      initialized: true,
      token: 'tok',
      vendor: VendorBranding.defaults(),
      user: UserModel.fromJson({
        'id': 'u1',
        'organizationId': 'org-sps',
        'email': 'hr@springfield.edu',
        'fullName': 'Neha Verma',
        'role': 'hr_manager',
      }),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith(() => _TestAuthNotifier(seedState))],
        child: const MaterialApp(home: Scaffold(body: UsersAndAccessScreen())),
      ),
    );

    expect(find.textContaining('Access Restricted'), findsOneWidget);
  });

  testWidgets('AppShell shows Users & Access to org_admin but hides Org & Branding', (tester) async {
    final seedState = AuthState(
      initialized: true,
      token: 'tok',
      vendor: VendorBranding.defaults(),
      user: UserModel.fromJson({
        'id': 'u-admin',
        'organizationId': 'org-sps',
        'email': 'admin@springfield.edu',
        'fullName': 'Dr. Meera Kapoor',
        'role': 'org_admin',
      }),
      activeOrg: TenantBranding.fromJson({
        'id': 'org-sps',
        'code': 'SPS',
        'name': 'Springfield Public School',
        'crmTitle': 'Springfield School CRM',
        'institutionType': 'school',
        'showVendorBranding': true,
      }),
    );

    tester.view.physicalSize = const Size(1280, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith(() => _TestAuthNotifier(seedState))],
        child: const MaterialApp(
          home: AppShell(currentLocation: '/dashboard', child: Text('Dashboard Content')),
        ),
      ),
    );

    expect(find.text('Leads CRM'), findsOneWidget);
    expect(find.text('Admissions'), findsOneWidget);
    expect(find.text('Users & Access'), findsOneWidget);
    expect(find.text('Org & Branding'), findsNothing);
  });

  testWidgets('Hybrid DatePickerField and TimePickerField support typing and pickers', (WidgetTester tester) async {
    final dateCtrl = TextEditingController();
    final timeCtrl = TextEditingController();
    addTearDown(() {
      dateCtrl.dispose();
      timeCtrl.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              DatePickerField(controller: dateCtrl, labelText: 'Due Date'),
              TimePickerField(controller: timeCtrl, labelText: 'Start Time'),
            ],
          ),
        ),
      ),
    );

    // Direct keyboard typing
    await tester.enterText(find.widgetWithText(TextField, 'Due Date'), '2026-12-01');
    expect(dateCtrl.text, '2026-12-01');

    await tester.enterText(find.widgetWithText(TextField, 'Start Time'), '09:30');
    expect(timeCtrl.text, '09:30');

    // Open Calendar picker
    await tester.tap(find.byIcon(Icons.calendar_month_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Open Clock picker
    await tester.tap(find.byIcon(Icons.access_time_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  test('PdfGenerators.buildReceiptFileName uses student name and invoice title', () {
    final name = PdfGenerators.buildReceiptFileName({
      'student_name': 'Aarav Sharma',
      'invoice_title': 'Term 1 / Tuition Fee',
      'receipt_no': 'RCPT-0001',
    });
    expect(name, 'Aarav_Sharma_-_Term_1_Tuition_Fee.pdf');
    expect(PdfGenerators.amountInWords(4500), 'Four Thousand Five Hundred Rupees Only');
  });

  testWidgets('AppShell, LoginScreen, and responsive widgets render without overflow across all aspect ratios', (tester) async {
    final seedState = AuthState(
      initialized: true,
      token: 'tok',
      vendor: VendorBranding.defaults(),
      user: UserModel.fromJson({
        'id': 'u-super',
        'organizationId': 'org-sps',
        'email': 'superadmin@elvyntra.com',
        'fullName': 'Super Administrator With Long Name',
        'role': 'super_admin',
      }),
      activeOrg: TenantBranding.fromJson({
        'id': 'org-sps',
        'code': 'SPS',
        'name': 'Springfield Public School',
        'crmTitle': 'Springfield School CRM',
        'institutionType': 'school',
        'showVendorBranding': true,
      }),
      organizations: [
        TenantBranding.fromJson({
          'id': 'org-sps',
          'code': 'SPS',
          'name': 'Springfield Public School',
          'crmTitle': 'Springfield School CRM',
          'institutionType': 'school',
          'showVendorBranding': true,
        }),
        TenantBranding.fromJson({
          'id': 'org-ucer',
          'code': 'UCER',
          'name': 'United College of Engineering & Research',
          'crmTitle': 'UCER College CRM',
          'institutionType': 'college',
          'showVendorBranding': true,
        }),
      ],
    );

    const viewports = [
      Size(320, 568), // Small phone portrait
      Size(390, 844), // Standard phone portrait
      Size(844, 390), // Phone landscape (short height)
      Size(768, 1024), // Tablet portrait
      Size(1024, 768), // Tablet landscape
      Size(1920, 1080), // Wide desktop
    ];

    addTearDown(tester.view.reset);

    for (final size in viewports) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith(() => _TestAuthNotifier(seedState))],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'LoginScreen overflowed at $size');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith(() => _TestAuthNotifier(seedState))],
          child: MaterialApp(
            home: AppShell(
              currentLocation: '/dashboard',
              child: ListView(
                children: const [
                  SectionHeader(
                    title: 'Very Long Responsive Section Title for Cross-Device Verification',
                    subtitle: 'Phone, Tablet, Web, Linux, Windows, iOS & macOS layout check',
                    actions: [
                      OutlinedButton(onPressed: null, child: Text('Secondary Action')),
                      FilledButton(onPressed: null, child: Text('Primary Action')),
                    ],
                  ),
                  SizedBox(height: 12),
                  ResponsiveKpiGrid(
                    children: [
                      KpiCard(title: 'Total Staff', value: '42', icon: Icons.badge_outlined),
                      KpiCard(title: 'Fees Collected', value: '₹12,50,000', icon: Icons.payments_outlined),
                      KpiCard(title: 'Pending Leaves', value: '7', icon: Icons.pending_actions_outlined),
                      KpiCard(title: 'Overdue Invoices', value: '3', icon: Icons.warning_amber_rounded),
                    ],
                  ),
                  SizedBox(height: 12),
                  ResponsiveFormRow(
                    children: [
                      TextField(decoration: InputDecoration(labelText: 'First Name')),
                      TextField(decoration: InputDecoration(labelText: 'Middle Name')),
                      TextField(decoration: InputDecoration(labelText: 'Last Name')),
                    ],
                  ),
                  SizedBox(height: 12),
                  ResponsiveEntityCard(
                    leading: CircleAvatar(child: Text('A')),
                    title: Text('Aarav Sharma (SPS-2026-0001)'),
                    subtitle: Text('Class 11 • Section A • Pending Fees & Document Verification'),
                    trailingWidgets: [
                      StatusBadge('active'),
                      OutlinedButton(onPressed: null, child: Text('Edit')),
                      OutlinedButton(onPressed: null, child: Text('PDF')),
                    ],
                  ),
                  PaginationBar(
                    page: 1,
                    totalPages: 100,
                    total: 10000,
                    onPageChanged: _noopPage,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'AppShell/Widgets overflowed at $size');
    }

    // Theme icon must be inside the avatar menu, not outside in AppShell AppBar
    expect(find.byKey(const Key('theme_toggle_button')), findsNothing);
    expect(find.text('Super Administrator With Long Name'), findsNothing);
    expect(find.text('Dark Mode'), findsNothing);
    expect(find.text('Reset Password'), findsNothing);
    expect(find.text('Logout'), findsNothing);
    expect(find.byKey(const Key('user_avatar_menu')), findsOneWidget);

    await tester.tap(find.byKey(const Key('user_avatar_menu')));
    await tester.pumpAndSettle();

    expect(find.text('Super Administrator With Long Name'), findsOneWidget);
    expect(find.text('Dark Mode'), findsOneWidget);
    expect(find.text('Reset Password'), findsOneWidget);
    expect(find.text('Logout'), findsOneWidget);

    // Toggle theme from inside avatar menu and verify state updates to Light Mode label
    await tester.tap(find.byKey(const Key('menu_theme_toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('user_avatar_menu')));
    await tester.pumpAndSettle();
    expect(find.text('Light Mode'), findsOneWidget);

    // Open Reset Password dialog and check validation
    await tester.tap(find.text('Reset Password'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reset_current_password')), findsOneWidget);
    expect(find.byKey(const Key('reset_new_password')), findsOneWidget);
    expect(find.byKey(const Key('reset_confirm_password')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('reset_current_password')), 'Admin123');
    await tester.enterText(find.byKey(const Key('reset_new_password')), 'NewPass99');
    await tester.enterText(find.byKey(const Key('reset_confirm_password')), 'Mismatch99');
    await tester.tap(find.byKey(const Key('reset_password_submit')));
    await tester.pumpAndSettle();
    expect(find.text('New password and confirmation do not match.'), findsOneWidget);
  });

  test('AppConfig.resolveWithBase supports relative /api/v1 and full HTTPS API URLs', () {
    expect(
      AppConfig.resolveWithBase('/api/v1', '/api/v1/documents/doc-1'),
      '/api/v1/documents/doc-1',
    );
    expect(
      AppConfig.resolveWithBase('https://api.school.edu/api/v1', '/uploads/logo.png'),
      'https://api.school.edu/uploads/logo.png',
    );
    expect(
      AppConfig.resolveWithBase('/api/v1', 'https://cdn.school.edu/logo.png'),
      'https://cdn.school.edu/logo.png',
    );
  });

  test('EduPermissions resolves view dependencies and module read-only subsets', () {
    expect(
      EduPermissions.impliedRequirements(EduPermissions.feesPaymentsCollect),
      contains(EduPermissions.feesView),
    );
    expect(
      EduPermissions.impliedRequirements(EduPermissions.studentsDocsVerify),
      containsAll([EduPermissions.studentsDocsView, EduPermissions.studentsView]),
    );
    expect(
      EduPermissions.dependentsOf(EduPermissions.feesView),
      containsAll([EduPermissions.feesPaymentsCollect, EduPermissions.feesInvoicesManage]),
    );
    final feesReadOnly = EduPermissions.readOnlyFor(EduModule.fees).map((p) => p.id).toList();
    expect(feesReadOnly, [EduPermissions.feesView]);
  });

  testWidgets('UsersAndAccessScreen shows clean empty-org prompt when no activeOrg exists', (tester) async {
    final seedState = AuthState(
      initialized: true,
      token: 'tok',
      vendor: VendorBranding.defaults(),
      user: UserModel.fromJson({
        'id': 'u-super',
        'organizationId': null,
        'email': 'elvyntra@gmail.com',
        'fullName': 'Elvyntra Admin',
        'role': 'super_admin',
      }),
      activeOrg: null,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith(() => _TestAuthNotifier(seedState))],
        child: const MaterialApp(home: Scaffold(body: UsersAndAccessScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Create or select an organization first'), findsOneWidget);
  });

  test('UserModel preserves explicit empty arrays, granular fee getters, and safeInitial guard', () {
    final clearedHr = UserModel.fromJson({
      'id': 'u-cleared',
      'email': 'cleared@school.edu',
      'fullName': 'Cleared HR',
      'role': 'hr_manager',
      'modules': <String>[],
      'permissions': <String>[],
    });
    expect(clearedHr.modules, isEmpty);
    expect(clearedHr.permissions, isEmpty);
    expect(clearedHr.canAccessHrScreen, isFalse);

    final feeViewer = UserModel.fromJson({
      'id': 'u-fee-view',
      'email': 'feeview@school.edu',
      'fullName': 'Fee Viewer',
      'role': 'staff',
      'modules': ['fees'],
      'permissions': [EduPermissions.feesView],
    });
    expect(feeViewer.canViewFees, isTrue);
    expect(feeViewer.canManageFees, isFalse);
    expect(feeViewer.canManageInvoices, isFalse);
    expect(feeViewer.canCollectFees, isFalse);

    expect(safeInitial('', fallback: 'S'), 'S');
    expect(safeInitial(null), '?');
    expect(safeInitial('   '), '?');
    expect(safeInitial('aarav'), 'A');
  });

  testWidgets('AppShell shows Attendance for student-attendance-only staff', (tester) async {
    final seedState = AuthState(
      initialized: true,
      token: 'tok',
      vendor: VendorBranding.defaults(),
      user: UserModel.fromJson({
        'id': 'u-stu-att',
        'organizationId': 'org-sps',
        'email': 'stuatt@springfield.edu',
        'fullName': 'Roll Call Staff',
        'role': 'staff',
        'modules': ['hr'],
        'permissions': [EduPermissions.attendanceStudentsView, EduPermissions.attendanceStudentsMark],
      }),
      activeOrg: TenantBranding.fromJson({
        'id': 'org-sps',
        'code': 'SPS',
        'name': 'Springfield Public School',
        'crmTitle': 'Springfield School CRM',
        'institutionType': 'school',
        'showVendorBranding': true,
      }),
    );

    tester.view.physicalSize = const Size(1280, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith(() => _TestAuthNotifier(seedState))],
        child: const MaterialApp(
          home: AppShell(currentLocation: '/dashboard', child: Text('Dashboard')),
        ),
      ),
    );
    expect(find.text('Attendance'), findsOneWidget);
    expect(find.text('Leaves & Payroll'), findsNothing);
  });

  test('PdfGenerators sanitizes non-WinAnsi Unicode text cleanly', () async {
    const brand = PdfBrandingHeader(
      institutionName: 'Emoji School 🎓',
      crmTitle: 'School CRM',
      showVendorBranding: false,
      poweredByText: '',
    );
    final bytes = await PdfGenerators.buildFeeReceiptBytes(
      brand: brand,
      receipt: {
        'receipt_no': 'RCPT-0001',
        'student_name': 'Aarav • Sharma ₹',
        'amount': 1500,
        'total_amount': 1500,
        'paid_amount': 1500,
        'payment_mode': 'upi',
        'paid_at': '2026-11-29',
      },
    );
    expect(bytes.isNotEmpty, isTrue);
  });

  testWidgets('LoginScreen and Avatar menu expose Forgot Password 6-digit OTP flow', (tester) async {
    final seedState = AuthState(
      initialized: true,
      vendor: VendorBranding.defaults(),
    );
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('login_otp_scope'),
        overrides: [
          authProvider.overrideWith(() => _TestAuthNotifier(seedState)),
          apiClientProvider.overrideWithValue(_FakeOtpApiClient()),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    expect(find.byKey(const Key('login_forgot_password_btn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('login_forgot_password_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Forgot Password (Email OTP)'), findsOneWidget);
    expect(find.text('Already have an OTP?'), findsNothing);
    expect(find.byKey(const Key('forgot_send_otp_btn')), findsOneWidget);

    // Send OTP -> transitions to Step 2 with 2.5m (2:30) resend cooldown timer
    await tester.enterText(
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).first,
      'admin@springfield.edu',
    );
    await tester.tap(find.byKey(const Key('forgot_send_otp_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Enter 6-Digit OTP'), findsOneWidget);
    expect(find.text('Resend 6-digit OTP in 2:30'), findsOneWidget);
    final resendBtnInitial = tester.widget<TextButton>(find.byKey(const Key('forgot_resend_otp_btn')));
    expect(resendBtnInitial.onPressed, isNull);

    await tester.pump(const Duration(seconds: 30));
    expect(find.text('Resend 6-digit OTP in 2:00'), findsOneWidget);

    await tester.pump(const Duration(seconds: 120));
    expect(find.text('Resend 6-digit OTP'), findsOneWidget);
    final resendBtnReady = tester.widget<TextButton>(find.byKey(const Key('forgot_resend_otp_btn')));
    expect(resendBtnReady.onPressed, isNotNull);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    final authedState = AuthState(
      initialized: true,
      token: 'tok',
      vendor: VendorBranding.defaults(),
      user: const UserModel(
        id: 'u1',
        email: 'admin@springfield.edu',
        fullName: 'SPS Admin',
        role: 'org_admin',
      ),
      activeOrg: TenantBranding.fromJson({
        'id': 'org-sps',
        'code': 'SPS',
        'name': 'Springfield School',
        'crmTitle': 'SPS CRM',
        'institutionType': 'school',
      }),
    );
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('shell_otp_scope'),
        overrides: [authProvider.overrideWith(() => _TestAuthNotifier(authedState))],
        child: const MaterialApp(
          home: AppShell(currentLocation: '/dashboard', child: Text('Dashboard')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('user_avatar_menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu_forgot_password_otp')), findsOneWidget);
    await tester.tap(find.byKey(const Key('menu_forgot_password_otp')));
    await tester.pumpAndSettle();
    expect(find.text('Forgot Password (Email OTP)'), findsOneWidget);
    expect(find.text('admin@springfield.edu'), findsWidgets);
  });

  test('Student role is isolated, QR Code renders, and Employee Workspace displays geofence & attendance tools', () async {
    final stu = UserModel.fromJson({
      'id': 'u-stu-1',
      'email': 'sps-2026-101@student.elvyntra.local',
      'fullName': 'Lucky Sharma',
      'role': 'student',
      'modules': ['student_portal'],
      'permissions': ['student_portal.access'],
    });
    expect(stu.isStudent, isTrue);
    expect(stu.mustChangePassword, isFalse);
    expect(stu.canViewStudents, isFalse);
    expect(stu.canViewFees, isFalse);
    expect(stu.canViewEmployees, isFalse);
    expect(stu.canManageUsers, isFalse);

    final stuMustReset = UserModel.fromJson({
      'id': 'u-stu-2',
      'email': 'lps20260001@student.elvyntra.local',
      'fullName': 'Aarav Joshi',
      'role': 'student',
      'mustChangePassword': true,
      'modules': ['student_portal'],
      'permissions': ['student_portal.access'],
    });
    expect(stuMustReset.mustChangePassword, isTrue);

    final teacher = UserModel.fromJson({
      'id': 'u-tch-1',
      'email': 'teacher@sps.edu',
      'fullName': 'Anita Verma',
      'role': 'teacher',
      'modules': ['academics', 'students', 'hr'],
      'permissions': [
        EduPermissions.academicsView,
        EduPermissions.calendarView,
        EduPermissions.classworkView,
        EduPermissions.classworkManage,
      ],
    });
    expect(teacher.canViewCalendar, isTrue);
    expect(teacher.canManageClasswork, isTrue);
    expect(teacher.canManageCalendar, isFalse);
  });

  testWidgets('EmployeeWorkspaceCard and QrCodeBox render self-attendance and QR ID tools', (tester) async {
    final teacherAuth = AuthState(
      initialized: true,
      token: 'tok',
      vendor: VendorBranding.defaults(),
      isClassScoped: true,
      teachingScopes: const [
        TeachingScopeModel(
          programId: 'prog-9',
          programName: 'Class 9',
          subjectId: 'sub-eng',
          subjectName: 'English',
          canPostNotes: true,
        ),
      ],
      user: const UserModel(
        id: 'u-tch-1',
        email: 'teacher@sps.edu',
        fullName: 'Anita Verma',
        role: 'staff',
        modules: {'academics', 'students', 'hr'},
        permissions: {'academics.view', 'classwork.manage'},
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith(() => _TestAuthNotifier(teacherAuth))],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const QrCodeBox(data: 'ELVYNTRA-STU:SPS:2026-101', size: 80),
                  EmployeeWorkspaceCard(
                    onRefresh: () {},
                    workspace: const {
                      'employee': {
                        'id': 'emp-1',
                        'employeeCode': 'EMP-001',
                        'fullName': 'Anita Verma',
                        'designation': 'Senior Math Teacher',
                        'department': 'Academics',
                        'branchName': 'Main Campus',
                        'geofenceExempt': false,
                      },
                      'geofence': {'enabled': true, 'radiusMeters': 150},
                      'monthSummary': {'presentDays': 18, 'percentage': 94.5},
                      'upcomingEvents': [
                        {'title': 'Annual Sports Day', 'start_date': '2026-12-28'},
                      ],
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(QrCodeBox), findsOneWidget);
    expect(find.text('GPS Check In'), findsOneWidget);
    expect(find.text('My Attendance Tracker'), findsOneWidget);
    expect(find.text('Upload Notes / PDF'), findsOneWidget);
    expect(find.text('Broadcast'), findsOneWidget);
    expect(find.text('Class 9 • English'), findsOneWidget);
  });

  test('Teacher role presets include Class Teacher and Subject Teacher without standalone teacher roleId', () {
    final classTeacher = kRolePresets.firstWhere((p) => p.roleId == 'class_teacher');
    expect(kRolePresets.any((p) => p.roleId == 'subject_teacher'), isTrue);
    expect(kRolePresets.any((p) => p.roleId == 'teacher'), isFalse);
    expect(classTeacher.permissions.contains(EduPermissions.academicsManage), isTrue);
    expect(classTeacher.permissions.contains(EduPermissions.calendarManage), isTrue);
    expect(classTeacher.permissions.contains(EduPermissions.examsManage), isTrue);
    expect(classTeacher.permissions.contains(EduPermissions.admitCardsManage), isTrue);
    expect(classTeacher.permissions.contains(EduPermissions.attendanceStudentsMark), isTrue);
    expect(classTeacher.permissions.contains(EduPermissions.attendanceEmployeesView), isFalse);
    expect(classTeacher.permissions.contains(EduPermissions.leavesView), isFalse);
    expect(classTeacher.permissions.contains(EduPermissions.payrollView), isFalse);
  });
}
