import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/auth/student_auth_provider.dart';
import 'core/theme/student_theme_provider.dart';
import 'features/auth/student_login_screen.dart';
import 'features/portal/student_portal_home.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: StudentApp()));
}

class StudentApp extends ConsumerWidget {
  const StudentApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(studentAuthProvider);
    final themeMode = ref.watch(studentThemeProvider);

    return MaterialApp(
      title: '${auth.orgName} Student App',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: buildStudentLightTheme(),
      darkTheme: buildStudentDarkTheme(),
      home: !auth.initialized
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : (auth.isAuthenticated ? const StudentPortalHome() : const StudentLoginScreen()),
    );
  }
}
