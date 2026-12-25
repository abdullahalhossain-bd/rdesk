import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/rdesk_ui.dart';

/// Keep these in sync with `flutter.versionCode` and `flutter.versionName`
/// in `android/local.properties` / `pubspec.yaml` whenever you release a new APK.
const int kAppVersionCode = 1;
const String kAppVersionName = '0.1.0';

/// Public Worker config endpoint returning minVersionCode and notice text.
const String kAppConfigUrl =
    'https://rdesk-signaling.mda403159.workers.dev/app-config';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.minVersionCode,
    required this.latestVersionCode,
    required this.latestVersionName,
    required this.title,
    required this.notice,
    required this.updateUrl,
  });

  final int minVersionCode;
  final int latestVersionCode;
  final String latestVersionName;
  final String title;
  final String notice;
  final String updateUrl;

  bool get isBlocked => kAppVersionCode < minVersionCode;

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
    final minVer = (json['minVersionCode'] is num)
        ? (json['minVersionCode'] as num).toInt()
        : 1;
    final latestVer = (json['latestVersionCode'] is num)
        ? (json['latestVersionCode'] as num).toInt()
        : minVer;
    final latestName = (json['latestVersionName'] as String?)?.trim() ?? '';
    final title = (json['title'] as String?)?.trim();
    final notice = (json['notice'] as String?)?.trim() ?? '';
    final updateUrl = (json['updateUrl'] as String?)?.trim() ?? '';

    return AppUpdateInfo(
      minVersionCode: minVer,
      latestVersionCode: latestVer,
      latestVersionName: latestName.isEmpty ? kAppVersionName : latestName,
      title: (title == null || title.isEmpty) ? 'Update Required' : title,
      notice: notice,
      updateUrl: updateUrl,
    );
  }
}

class AppUpdateGate {
  static Future<AppUpdateInfo?> check() async {
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final req = await client
          .getUrl(Uri.parse(kAppConfigUrl))
          .timeout(const Duration(seconds: 6));
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 6));
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return AppUpdateInfo.fromJson(decoded);
      }
      if (decoded is Map) {
        return AppUpdateInfo.fromJson(Map<String, dynamic>.from(decoded));
      }
      return null;
    } catch (_) {
      // Fail open on temporary network errors so offline users aren't falsely locked.
      return null;
    } finally {
      client?.close(force: true);
    }
  }
}

/// Full-screen, non-dismissible gate shown when `kAppVersionCode < minVersionCode`.
class RDeskForceUpdateScreen extends StatelessWidget {
  const RDeskForceUpdateScreen({
    super.key,
    required this.info,
    required this.checking,
    required this.onRetry,
  });

  final AppUpdateInfo info;
  final bool checking;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasNotice = info.notice.isNotEmpty;
    final hasUrl = info.updateUrl.isNotEmpty;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: RDeskTokens.background,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: RDeskTokens.accent.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: RDeskTokens.accent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Icon(
                          Icons.system_update_rounded,
                          size: 34,
                          color: RDeskTokens.accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      info.title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFFF1F6F3),
                          ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'This version of RDesk is no longer supported. Please install the latest version to continue.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: const Color(0xFFAFBDB6),
                          ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A2522),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF2A3933)),
                      ),
                      child: Text(
                        'Your version: $kAppVersionName ($kAppVersionCode)  •  Required: ${info.latestVersionName} (${info.minVersionCode}+)',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: RDeskTokens.accent,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    if (hasNotice) ...[
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFF121B19),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFFE6B65C).withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.campaign_rounded,
                                  size: 18,
                                  color: Color(0xFFE6B65C),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Notice',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelLarge
                                      ?.copyWith(
                                        color: const Color(0xFFE6B65C),
                                      ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              info.notice,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                    color: const Color(0xFFF1F6F3),
                                    height: 1.5,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    if (hasUrl) ...[
                      FilledButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: info.updateUrl),
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Update link copied. Paste it in your browser to download.',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Copy Update Link'),
                      ),
                      const SizedBox(height: 10),
                    ],
                    OutlinedButton.icon(
                      onPressed: checking ? null : onRetry,
                      icon: checking
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: scheme.primary,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(checking ? 'Checking...' : 'Check Again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
