import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:elvyntra_student_app/core/auth/student_auth_provider.dart';
import 'package:elvyntra_student_app/features/auth/student_login_screen.dart';
import 'package:elvyntra_student_app/shared/qr_code_widget.dart';

class _TestStudentAuthNotifier extends StudentAuthNotifier {
  final StudentAuthState initial;
  _TestStudentAuthNotifier(this.initial);

  @override
  StudentAuthState build() => initial;
}

void main() {
  testWidgets('StudentLoginScreen renders Student ID, Password, and Sign In button', (tester) async {
    const authState = StudentAuthState(
      initialized: true,
      activeOrg: {'name': 'Lucky Public School', 'primaryColor': '#15803D'},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [studentAuthProvider.overrideWith(() => _TestStudentAuthNotifier(authState))],
        child: const MaterialApp(home: StudentLoginScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Lucky Public School Student App'), findsOneWidget);
    expect(find.byKey(const Key('student_login_id')), findsOneWidget);
    expect(find.byKey(const Key('student_login_password')), findsOneWidget);
    expect(find.byKey(const Key('student_login_submit')), findsOneWidget);
    expect(find.text('Powered by Elvyntra'), findsOneWidget);
  });

  testWidgets('StudentQrBox renders QR code container', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: StudentQrBox(data: 'ELVYNTRA-STU:LPS:lps20260001')),
        ),
      ),
    );
    expect(find.byType(StudentQrBox), findsOneWidget);
  });
}
