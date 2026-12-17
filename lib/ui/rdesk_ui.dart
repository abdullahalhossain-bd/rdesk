import 'package:flutter/material.dart';

class RDeskPageHeader extends StatelessWidget {
  const RDeskPageHeader({super.key, required this.title, required this.subtitle, this.eyebrow = 'RDESK', this.trailing});
  final String title;
  final String subtitle;
  final String eyebrow;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 22),
      child: LayoutBuilder(builder: (context, constraints) {
        final colors = Theme.of(context).colorScheme;
        final heading = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(eyebrow, style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: const Color(0xFF55D6A5), fontWeight: FontWeight.w800, letterSpacing: 2,
            )),
            const SizedBox(height: 8),
            Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800, fontSize: 28, letterSpacing: -1.1,
            )),
            const SizedBox(height: 5),
            Text(subtitle, style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant, height: 1.4,
            )),
          ],
        );
        if (trailing == null) return heading;
        if (constraints.maxWidth < 390) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            heading,
            const SizedBox(height: 12),
            Align(alignment: Alignment.centerLeft, child: trailing!),
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: heading),
          const SizedBox(width: 12),
          trailing!,
        ]);
      }),
    );
  }
}

class RDeskPanel extends StatelessWidget {
  const RDeskPanel({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.margin = const EdgeInsets.only(bottom: 14), this.accent = false});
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
        color: accent ? const Color(0xFF14231F) : const Color(0xFF111B19),
        borderRadius: BorderRadius.circular(18),
        border: accent
            ? const Border(left: BorderSide(color: Color(0xFF55D6A5), width: 2.5))
            : null,
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: .12), blurRadius: 18, offset: const Offset(0, 7)),
        ],
      ),
      child: child,
    );
  }
}

class RDeskStatusBadge extends StatelessWidget {
  const RDeskStatusBadge({super.key, required this.label, required this.color, this.icon = Icons.circle});
  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withValues(alpha: .25)),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 13, color: color),
      const SizedBox(width: 7),
      Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .2)),
    ]),
  );
}

class RDeskSectionTitle extends StatelessWidget {
  const RDeskSectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(children: [
      Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.2))),
      if (trailing != null) trailing!,
    ]),
  );
}

class RDeskEmptyState extends StatelessWidget {
  const RDeskEmptyState({super.key, required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 48),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 66, height: 66,
          decoration: BoxDecoration(color: colors.primary.withValues(alpha: .10), borderRadius: BorderRadius.circular(21)),
          child: Icon(icon, size: 30, color: colors.primary),
        ),
        const SizedBox(height: 18),
        Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 7),
        Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant, height: 1.5)),
        if (action != null) ...[const SizedBox(height: 18), action!],
      ]),
    ));
  }
}
