import 'package:flutter/material.dart';

import '../app_state.dart';
import 'rdesk_ui.dart';
import 'other.dart';

class MorePage extends StatelessWidget {
  const MorePage({super.key, required this.state});
  final AppState state;

  void _open(BuildContext context, String title, Widget page) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('RDesk')),
          body: SafeArea(child: page),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
      children: [
        RDeskPageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const RDeskPageHeader(
                eyebrow: 'PREFERENCES / ACTIVITY',
                title: 'More',
                subtitle: 'Security, session history and app preferences.',
              ),
              RDeskPanel(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _MoreItem(
                      icon: Icons.shield_outlined,
                      title: 'Security & permissions',
                      subtitle: 'Accessibility, device identity and audit log',
                      onTap: () => _open(context, 'Security & permissions',
                          SecurityPage(state: state)),
                    ),
                    Divider(height: 1, color: colors.outlineVariant),
                    _MoreItem(
                      icon: Icons.history_rounded,
                      title: 'Recent activity',
                      subtitle: 'Review previous remote sessions',
                      onTap: () => _open(context, 'Recent activity',
                          RecentsPage(state: state)),
                    ),
                    Divider(height: 1, color: colors.outlineVariant),
                    _MoreItem(
                      icon: Icons.tune_rounded,
                      title: 'Settings',
                      subtitle: 'Connection status and app information',
                      onTap: () => _open(
                          context, 'Settings', SettingsPage(state: state)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              RDeskPanel(
                child: Row(
                  children: [
                    Icon(Icons.lock_outline_rounded,
                        color: colors.primary, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'RDesk keeps remote access under the device owner’s approval. You can end an active session at any time.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant, height: 1.5),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MoreItem extends StatelessWidget {
  const _MoreItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      minVerticalPadding: 14,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: colors.primary.withValues(alpha: .11),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(icon, color: colors.primary),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}
