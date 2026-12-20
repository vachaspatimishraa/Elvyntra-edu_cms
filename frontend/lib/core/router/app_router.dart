import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../auth/auth_provider.dart';
import '../../features/academics/academics_screen.dart';
import '../../features/admissions/admissions_screen.dart';
import '../../features/admissions/leads_screen.dart';
import '../../features/attendance/attendance_screen.dart';
import '../../features/auth/login_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/employees/employees_screen.dart';
import '../../features/exams/exams_screen.dart';
import '../../features/fees/fees_screen.dart';
import '../../features/hr/hr_screen.dart';
import '../../features/organizations/org_integrations_screen.dart';
import '../../features/organizations/organizations_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/student_portal/student_portal_shell.dart';
import '../../features/students/students_screen.dart';
import '../../features/users/users_and_access_screen.dart';
import '../../shared/widgets/app_shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authProvider);

  return GoRouter(
    initialLocation: '/dashboard',
    redirect: (_, state) {
      if (!auth.initialized) return null;
      final loggingIn = state.matchedLocation == '/login';
      if (!auth.isAuthenticated) {
        return loggingIn ? null : '/login';
      }
      final user = auth.user!;
      if (user.isStudent) {
        return state.matchedLocation.startsWith('/student-home') ? null : '/student-home';
      }
      if (loggingIn || state.matchedLocation.startsWith('/student-home')) {
        return '/dashboard';
      }

      final loc = state.matchedLocation;
      if (loc.startsWith('/fees') && !user.canViewFees) return '/dashboard';
      if (loc.startsWith('/organizations') && !user.isSuperAdmin) return '/dashboard';
      if (loc.startsWith('/integrations') && !user.isAdmin) return '/dashboard';
      if (loc.startsWith('/users-access') && !user.canManageUsers) return '/dashboard';
      if (loc.startsWith('/leads') && !user.canViewLeads) return '/dashboard';
      if (loc.startsWith('/admissions') && !user.canViewAdmissions) return '/dashboard';
      if (loc.startsWith('/academics') && !user.canViewAcademics) return '/dashboard';
      if (loc.startsWith('/exams') && !user.canViewExams) return '/dashboard';
      if (loc.startsWith('/students') && !user.canViewStudents) return '/dashboard';
      if (loc.startsWith('/employees') && !user.canViewEmployees) return '/dashboard';
      if (loc.startsWith('/attendance') && !user.canViewAttendance) return '/dashboard';
      if (loc.startsWith('/hr') && !user.canAccessHrScreen) return '/dashboard';

      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen()),
      GoRoute(path: '/student-home', builder: (_, _) => const StudentPortalShell()),
      ShellRoute(
        builder: (_, state, child) => AppShell(
          currentLocation: state.matchedLocation,
          child: child,
        ),
        routes: [
          GoRoute(path: '/dashboard', builder: (_, _) => const DashboardScreen()),
          GoRoute(path: '/leads', builder: (_, _) => const LeadsScreen()),
          GoRoute(path: '/admissions', builder: (_, _) => const AdmissionsScreen()),
          GoRoute(path: '/academics', builder: (_, _) => const AcademicsScreen()),
          GoRoute(path: '/exams', builder: (_, _) => const ExamsScreen()),
          GoRoute(path: '/students', builder: (_, _) => const StudentsScreen()),
          GoRoute(path: '/fees', builder: (_, _) => const FeesScreen()),
          GoRoute(path: '/employees', builder: (_, _) => const EmployeesScreen()),
          GoRoute(path: '/attendance', builder: (_, _) => const AttendanceScreen()),
          GoRoute(path: '/hr', builder: (_, _) => const HrScreen()),
          GoRoute(path: '/users-access', builder: (_, _) => const UsersAndAccessScreen()),
          GoRoute(path: '/integrations', builder: (_, _) => const OrgIntegrationsScreen()),
          GoRoute(path: '/organizations', builder: (_, _) => const OrganizationsScreen()),
        ],
      ),
    ],
  );
});
