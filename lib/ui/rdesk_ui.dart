import 'package:flutter/material.dart';

/// Shared RDesk design tokens. Keep screen-level styling semantic and consistent.
abstract final class RDeskTokens {
  static const background = Color(0xFF0B1110);
  static const surface = Color(0xFF121B19);
  static const surfaceRaised = Color(0xFF1A2522);
  static const surfaceHigh = Color(0xFF202D29);
  static const stroke = Color(0xFF2B3A35);
  static const foreground = Color(0xFFF1F6F3);
  static const muted = Color(0xFFAFBDB6);
  static const accent = Color(0xFF55D6A5);
  static const accentDeep = Color(0xFF153D30);
  static const warning = Color(0xFFE6B65C);
  static const danger = Color(0xFFE17878);

  /// Screen Watch (look only) and Screen Control (touch) never share a colour.
  static const watch = Color(0xFF7DB7FF);
  static const control = warning;

  static const space1 = 4.0;
  static const space2 = 8.0;
  static const space3 = 12.0;
  static const space4 = 16.0;
  static const space5 = 20.0;
  static const space6 = 24.0;
  static const space8 = 32.0;

  static const radiusSmall = 10.0;
  static const radiusMedium = 14.0;
  static const radiusLarge = 18.0;
  static const pageMaxWidth = 1120.0;
  static const motionFast = Duration(milliseconds: 160);
  static const motionStandard = Duration(milliseconds: 220);
}

class RDeskPageHeader extends StatelessWidget {
  const RDeskPageHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.eyebrow = 'RDESK',
    this.trailing,
  });

  final String title;
  final String subtitle;
  final String eyebrow;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow,
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.primary,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 7),
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              fontSize: 27,
              letterSpacing: -.8,
              height: 1.12,
            ),
          ),
        ),
        const SizedBox(height: 7),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Text(
            subtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.45,
            ),
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(
          top: RDeskTokens.space2, bottom: RDeskTokens.space6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (trailing == null) return heading;
          if (constraints.maxWidth < 390) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading,
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerLeft, child: trailing!),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: heading),
              const SizedBox(width: 14),
              Flexible(
                  child:
                      Align(alignment: Alignment.topRight, child: trailing!)),
            ],
          );
        },
      ),
    );
  }
}

class RDeskPanel extends StatelessWidget {
  const RDeskPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(RDeskTokens.space4),
    this.margin = const EdgeInsets.only(bottom: RDeskTokens.space3),
    this.accent = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: accent
            ? colors.primaryContainer.withValues(alpha: .34)
            : colors.surfaceContainer,
        borderRadius: BorderRadius.circular(RDeskTokens.radiusLarge),
        border: Border.all(
          color: accent
              ? colors.primary.withValues(alpha: .48)
              : colors.outlineVariant.withValues(alpha: .72),
          width: accent ? 1.2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: .10),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

class RDeskStatusBadge extends StatelessWidget {
  const RDeskStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon = Icons.circle,
  });

  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$label status',
        child: Container(
          constraints: const BoxConstraints(minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(RDeskTokens.radiusSmall),
            border: Border.all(color: color.withValues(alpha: .34)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: color),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .25,
                ),
              ),
            ],
          ),
        ),
      );
}

class RDeskSectionTitle extends StatelessWidget {
  const RDeskSectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: RDeskTokens.space3),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.25,
                    ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

class RDeskEmptyState extends StatelessWidget {
  const RDeskEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: RDeskTokens.space8, vertical: RDeskTokens.space8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(21),
                  border:
                      Border.all(color: colors.primary.withValues(alpha: .20)),
                ),
                child: Icon(icon, size: 30, color: colors.primary),
              ),
              const SizedBox(height: 18),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.5,
                      ),
                ),
              ),
              if (action != null) ...[
                const SizedBox(height: 18),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Keeps dashboard and settings content aligned on phones, tablets and desktop.
class RDeskPageBody extends StatelessWidget {
  const RDeskPageBody(
      {super.key,
      required this.child,
      this.maxWidth = RDeskTokens.pageMaxWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      );
}

/// User-facing name of a session capability or saved permission.
String capLabel(String cap) => switch (cap) {
      'view' => 'Screen Watch',
      'control' => 'Screen Control',
      'camera' => 'Camera',
      'location' => 'Location',
      'audio' => 'Microphone',
      'files' => 'File transfer',
      _ => cap,
    };
