import 'package:flutter/material.dart';
import '../core/config/app_config.dart';

/// Displays the Student App logo: custom org student logo if configured in
/// Elvyntra Super Admin panel, otherwise the bundled default student logo asset.
class StudentBrandLogo extends StatelessWidget {
  final String? networkLogoUrl;
  final double size;
  final double borderRadius;

  const StudentBrandLogo({
    super.key,
    this.networkLogoUrl,
    this.size = 56,
    this.borderRadius = 14,
  });

  @override
  Widget build(BuildContext context) {
    final resolved = AppConfig.resolveUrl(networkLogoUrl);
    final fallback = Image.asset(
      'assets/branding/student_logo.png',
      width: size,
      height: size,
      fit: BoxFit.cover,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: resolved.isNotEmpty
          ? Image.network(
              resolved,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            )
          : fallback,
    );
  }
}
