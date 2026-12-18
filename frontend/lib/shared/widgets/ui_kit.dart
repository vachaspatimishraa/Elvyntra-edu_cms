import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/config/brand_config.g.dart';
import '../../core/theme/app_theme.dart';

String formatCurrency(num? amount) {
  final fmt = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  return fmt.format(amount ?? 0);
}

String safeInitial(dynamic value, {String fallback = '?'}) {
  final trimmed = (value?.toString() ?? '').trim();
  if (trimmed.isEmpty) return fallback;
  return trimmed[0].toUpperCase();
}

String formatProgramLabel(dynamic name, [dynamic code]) {
  final n = (name?.toString() ?? '').trim();
  final c = (code?.toString() ?? '').trim();
  if (c.isNotEmpty) return '$n ($c)';
  return n;
}

Future<bool> confirmDeleteDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      insetPadding: AppResponsive.dialogInsetPadding(ctx),
      title: Text(title),
      content: AppResponsive.alertContent(
        ctx,
        maxWidth: 420,
        child: Text(message),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFDC2626),
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed == true;
}

void showAppSnack(BuildContext context, String message, {bool isError = false}) {
  final cleanMsg = message.replaceFirst(RegExp(r'^(ApiException|Exception):\s*'), '').trim();
  final messenger = ScaffoldMessenger.of(context);
  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      content: Row(
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
            color: Colors.white,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              cleanMsg.isEmpty ? (isError ? 'Something went wrong' : 'Done') : cleanMsg,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
      backgroundColor: isError ? const Color(0xFFDC2626) : AppTheme.lightPrimaryGreen,
      behavior: SnackBarBehavior.floating,
      duration: Duration(seconds: isError ? 5 : 3),
    ),
  );
}

/// Shared screen-size breakpoints and adaptive sizing helpers across
/// Phone, Tablet, Desktop, Web, Linux, Windows, Android, iOS, and macOS.
class AppResponsive {
  AppResponsive._();

  static double width(BuildContext context) => MediaQuery.sizeOf(context).width;
  static double height(BuildContext context) => MediaQuery.sizeOf(context).height;

  static bool isPhone(BuildContext context) => width(context) < 600;
  static bool isTablet(BuildContext context) => width(context) >= 600 && width(context) < 960;
  static bool isDesktop(BuildContext context) => width(context) >= 960;

  static EdgeInsets dialogInsetPadding(BuildContext context) {
    final w = width(context);
    final h = height(context);
    return EdgeInsets.symmetric(
      horizontal: w < 520 ? 12 : 24,
      vertical: h < 540 ? 12 : 24,
    );
  }

  /// Constrains an [AlertDialog] body width cleanly within the current viewport
  /// and keeps it vertically scrollable when keyboard/landscape limits height.
  static Widget alertContent(
    BuildContext context, {
    double maxWidth = 460,
    required Widget child,
  }) {
    final size = MediaQuery.sizeOf(context);
    final kbBottom = MediaQuery.viewInsetsOf(context).bottom;
    final horizontalPad = size.width < 520 ? 72.0 : 96.0;
    final w = math.max(220.0, math.min(maxWidth, size.width - horizontalPad));
    final maxH = math.max(160.0, size.height - kbBottom - 180.0);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: w, maxHeight: maxH),
      child: SizedBox(
        width: w,
        child: SingleChildScrollView(child: child),
      ),
    );
  }

  /// Responsive filter field width: full available width on narrow phones,
  /// 2-column friendly on tablets, and [preferred] on wide layouts.
  static double filterFieldWidth(
    double availableWidth, {
    double preferred = 220,
    bool isSearch = false,
  }) {
    if (availableWidth < 480) return availableWidth;
    if (availableWidth < 720) {
      return isSearch ? availableWidth : math.min(preferred, (availableWidth - 10) / 2);
    }
    return math.min(preferred, availableWidth);
  }
}

/// Modal container for multi-tab or list detail dialogs that adapts smoothly to
/// phones, landscape split screens, tablets, and desktop windows without overflowing.
class ResponsiveDialogShell extends StatelessWidget {
  final double maxWidth;
  final double maxHeight;
  final Widget child;

  const ResponsiveDialogShell({
    super.key,
    this.maxWidth = 820,
    this.maxHeight = 700,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final isPhone = size.width < 600;
    final hPad = isPhone ? 10.0 : 24.0;
    final vPad = size.height < 540 ? 10.0 : 24.0;
    final availW = math.max(260.0, size.width - hPad * 2);
    final availH = math.max(220.0, size.height - viewInsets.bottom - vPad * 2);

    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(maxWidth, availW),
          maxHeight: math.min(maxHeight, availH),
        ),
        child: child,
      ),
    );
  }
}

/// Lays out 2-3 form fields side-by-side when space allows and stacks vertically
/// on compact widths so inputs never squish or overflow.
class ResponsiveFormRow extends StatelessWidget {
  final List<Widget> children;
  final List<int>? flexes;
  final double spacing;
  final double minRowWidth;

  const ResponsiveFormRow({
    super.key,
    required this.children,
    this.flexes,
    this.spacing = 10,
    this.minRowWidth = 420,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    if (children.length == 1) return children.first;

    return LayoutBuilder(
      builder: (_, constraints) {
        final effectiveBreakpoint = children.length >= 3 ? math.max(minRowWidth, 480.0) : minRowWidth;
        if (constraints.maxWidth >= effectiveBreakpoint) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(width: spacing),
                Expanded(
                  flex: (flexes != null && i < flexes!.length) ? flexes![i] : 1,
                  child: children[i],
                ),
              ],
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < children.length; i++) ...[
              if (i > 0) SizedBox(height: spacing),
              children[i],
            ],
          ],
        );
      },
    );
  }
}

/// Equal-width responsive grid of KPI summary cards that adapts cleanly from
/// 1 column (very narrow), 2 columns (phones/tablets), to N columns (desktop).
class ResponsiveKpiGrid extends StatelessWidget {
  final List<Widget> children;
  final double minTileWidth;
  final double spacing;
  final int maxColumns;

  const ResponsiveKpiGrid({
    super.key,
    required this.children,
    this.minTileWidth = 175,
    this.spacing = 10,
    this.maxColumns = 5,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (_, constraints) {
        final maxW = constraints.maxWidth;
        int cols;
        if (maxW < 330) {
          cols = 1;
        } else if (maxW < 600) {
          cols = math.min(2, children.length);
        } else {
          final byWidth = ((maxW + spacing) / (minTileWidth + spacing)).floor();
          cols = byWidth.clamp(1, math.min(maxColumns, children.length));
        }
        final cardW = (maxW - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: children.map((c) => SizedBox(width: cardW, child: c)).toList(),
        );
      },
    );
  }
}

/// Adaptive list card that keeps actions to the right on wide screens and wraps
/// badges/buttons below the summary on narrow phones so text never squishes.
class ResponsiveEntityCard extends StatelessWidget {
  final VoidCallback? onTap;
  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final List<Widget> trailingWidgets;
  final Color? color;
  final ShapeBorder? shape;
  final EdgeInsetsGeometry? margin;

  const ResponsiveEntityCard({
    super.key,
    this.onTap,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailingWidgets = const [],
    this.color,
    this.shape,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color,
      shape: shape,
      margin: margin,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: LayoutBuilder(
            builder: (_, constraints) {
              final isWide = constraints.maxWidth >= 640 || trailingWidgets.isEmpty;
              final headerRow = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (leading != null) ...[
                    leading!,
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DefaultTextStyle.merge(
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600) ??
                              const TextStyle(fontWeight: FontWeight.w600),
                          child: title,
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 3),
                          DefaultTextStyle.merge(
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ) ??
                                const TextStyle(),
                            child: subtitle!,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (isWide && trailingWidgets.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.48),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: trailingWidgets,
                      ),
                    ),
                  ],
                ],
              );

              if (isWide || trailingWidgets.isEmpty) return headerRow;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  headerRow,
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: trailingWidgets,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String label;
  const StatusBadge(this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    final color = AppTheme.statusColor(label, brightness: Theme.of(context).brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label.replaceAll('_', ' ').toUpperCase(),
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class KpiCard extends StatelessWidget {
  final String title;
  final String value;
  final String? subtitle;
  final IconData icon;
  final Color? color;

  const KpiCard({
    super.key,
    required this.title,
    required this.value,
    this.subtitle,
    required this.icon,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = color ?? scheme.primary;
    final compact = AppResponsive.isPhone(context);
    return Card(
      child: Padding(
        padding: EdgeInsets.all(compact ? 12 : 16),
        child: Row(
          children: [
            Container(
              width: compact ? 36 : 44,
              height: compact ? 36 : 44,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: tint, size: compact ? 19 : 22),
            ),
            SizedBox(width: compact ? 10 : 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      style: (compact
                              ? Theme.of(context).textTheme.titleMedium
                              : Theme.of(context).textTheme.titleLarge)
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final compact = AppResponsive.isPhone(context);
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 10,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              BrandedTitleText(
                title,
                style: (compact
                        ? Theme.of(context).textTheme.titleLarge
                        : Theme.of(context).textTheme.headlineSmall)
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
            ],
          ),
          if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 46, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
            if (action != null) ...[
              const SizedBox(height: 14),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

class BrandedTitleText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final bool forceDarkSurface;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  const BrandedTitleText(
    this.text, {
    super.key,
    this.style,
    this.forceDarkSurface = false,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    final lower = text.toLowerCase();
    final idx = lower.indexOf('elvyntra');
    if (idx == -1) {
      return Text(text, style: style, maxLines: maxLines, overflow: overflow, textAlign: textAlign);
    }

    final isDark = forceDarkSurface || Theme.of(context).brightness == Brightness.dark;
    final baseInk = isDark ? const Color(0xFFFFFFFF) : const Color(0xFF111827);
    const limeInk = Color(0xFFA3E635);
    final baseStyle = (style ?? DefaultTextStyle.of(context).style).copyWith(color: baseInk);
    final wordmarkStyle = baseStyle.copyWith(
      fontWeight: FontWeight.w900,
      letterSpacing: -0.6,
    );

    final prefix = text.substring(0, idx);
    final suffix = text.substring(idx + 'elvyntra'.length);

    return Text.rich(
      TextSpan(
        style: baseStyle,
        children: [
          if (prefix.isNotEmpty) TextSpan(text: prefix),
          TextSpan(text: 'el', style: wordmarkStyle.copyWith(color: baseInk)),
          TextSpan(text: 'vy', style: wordmarkStyle.copyWith(color: limeInk)),
          TextSpan(text: 'n', style: wordmarkStyle.copyWith(color: baseInk)),
          TextSpan(text: 't', style: wordmarkStyle.copyWith(color: limeInk)),
          TextSpan(text: 'ra', style: wordmarkStyle.copyWith(color: baseInk)),
          if (suffix.isNotEmpty) TextSpan(text: suffix),
        ],
      ),
      maxLines: maxLines,
      overflow: overflow ?? TextOverflow.clip,
      textAlign: textAlign,
    );
  }
}

class BrandLogoAvatar extends StatelessWidget {
  final String? networkLogoUrl;
  final double size;
  final bool forceDarkSurface;

  const BrandLogoAvatar({
    super.key,
    this.networkLogoUrl,
    this.size = 40,
    this.forceDarkSurface = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = forceDarkSurface || Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? const Color(0xFFFFFFFF) : const Color(0xFF111827);
    const limeAccent = Color(0xFFA3E635);

    final initial = BrandConfig.shortName.trim().isNotEmpty
        ? BrandConfig.shortName.trim()[0].toUpperCase()
        : 'E';

    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              initial,
              style: TextStyle(
                color: textColor,
                fontSize: size * 0.62,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
                height: 1,
              ),
            ),
            Container(
              width: size * 0.16,
              height: size * 0.16,
              margin: EdgeInsets.only(top: size * 0.06, left: 1),
              decoration: const BoxDecoration(
                color: limeAccent,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PaginationBar extends StatelessWidget {
  final int page;
  final int totalPages;
  final int total;
  final ValueChanged<int> onPageChanged;

  const PaginationBar({
    super.key,
    required this.page,
    required this.totalPages,
    required this.total,
    required this.onPageChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (totalPages <= 1) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              'Page $page of $totalPages • $total total records',
              style: Theme.of(context).textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: page > 1 ? () => onPageChanged(page - 1) : null,
                icon: const Icon(Icons.chevron_left, size: 18),
                label: const Text('Prev'),
              ),
              OutlinedButton.icon(
                onPressed: page < totalPages ? () => onPageChanged(page + 1) : null,
                icon: const Icon(Icons.chevron_right, size: 18),
                label: const Text('Next'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
