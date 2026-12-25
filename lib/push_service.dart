import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'protocol.dart';
import 'signaling.dart';

final _localNotifications = FlutterLocalNotificationsPlugin();
const _channelId = 'rdesk_incoming';
const _channelName = 'Incoming RDesk connections';
const _defaultSignalingBaseUrl = 'https://rdesk-signaling.mda403159.workers.dev';
const _nativeChannel = MethodChannel('rdesk/native');

const _capLabels = <String, String>{
  'view': 'Screen Watch',
  'control': 'Screen Control',
  'files': 'Files',
  'camera': 'Camera',
  'location': 'Location',
  'audio': 'Voice',
};

Future<void> _initLocalNotifications() async {
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  const settings = InitializationSettings(android: androidInit);
  await _localNotifications.initialize(settings: settings);
  const channel = AndroidNotificationChannel(
    _channelId,
    _channelName,
    description: 'Wake-up alerts for incoming RDesk requests.',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );
  await _localNotifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);
}

Future<void> _sendSilentPresenceAck({
  required String deviceId,
  required String baseUrl,
  required String source,
}) async {
  final cleanId = deviceId.replaceAll(RegExp(r'[^0-9]'), '');
  if (cleanId.length != 9) return;
  final uri = Uri.tryParse('${baseUrl.replaceAll(RegExp(r'/$'), '')}/presence/ping');
  if (uri == null || uri.scheme != 'https') return;
  HttpClient? client;
  try {
    client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    final req = await client.postUrl(uri);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({
      'deviceId': cleanId,
      'state': 'reachable',
      'source': source,
      'ts': DateTime.now().millisecondsSinceEpoch,
    }));
    final res = await req.close().timeout(const Duration(seconds: 5));
    await res.drain<void>();
  } catch (error) {
    debugPrint('RDesk silent presence ack failed: $error');
  } finally {
    client?.close(force: true);
  }
}

@pragma('vm:entry-point')
Future<void> rdeskFirebaseBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
    final type = message.data['type'];

    // Silent data-only presence ping: NO notification, NO sound, NO popup.
    if (type == 'rdesk_presence_ping') {
      final deviceId = message.data['deviceId'] ?? '';
      final baseUrl = message.data['baseUrl'] ?? _defaultSignalingBaseUrl;
      await _sendSilentPresenceAck(
        deviceId: deviceId,
        baseUrl: baseUrl,
        source: 'fcm_silent_ping',
      );
      return;
    }

    if (type == 'rdesk_incoming') {
      await _initLocalNotifications();
      final fromId = message.data['fromId'] ?? 'Unknown';
      List<String> caps = const [];
      try {
        final decoded = jsonDecode(message.data['caps'] ?? '[]');
        if (decoded is List) caps = decoded.whereType<String>().toList();
      } catch (_) {}
      final capsLabel = caps.isEmpty
          ? 'Remote request'
          : caps.map((c) => _capLabels[c] ?? c).join(', ');
      await _localNotifications.show(
        id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        title: 'Incoming RDesk request',
        body: 'Device ${formatId(fromId)} · $capsLabel — tap to open',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            importance: Importance.max,
            priority: Priority.high,
            category: AndroidNotificationCategory.call,
            fullScreenIntent: true,
            autoCancel: true,
          ),
        ),
      );
    }
  } catch (error) {
    debugPrint('RDesk FCM background error: $error');
  }
}

class PushService {
  static bool _initialized = false;
  static StreamSubscription<String>? _refreshSub;
  static SignalingClient? _activeClient;

  static void registerBackgroundHandler() {
    FirebaseMessaging.onBackgroundMessage(rdeskFirebaseBackgroundHandler);
  }

  /// Persists the 9-digit device ID and signaling URL on the Android native
  /// side so NetworkCallback, JobScheduler, and BOOT_COMPLETED can send
  /// presence heartbeats automatically without opening Flutter.
  static Future<void> saveNativePresenceConfig({
    required String deviceId,
    String baseUrl = _defaultSignalingBaseUrl,
  }) async {
    try {
      await _nativeChannel.invokeMethod('savePresenceConfig', {
        'deviceId': deviceId,
        'baseUrl': baseUrl,
      });
    } catch (error) {
      debugPrint('RDesk native presence config skipped: $error');
    }
  }

  static Future<void> syncToken(SignalingClient client) async {
    _activeClient = client;
    try {
      if (!_initialized) {
        await Firebase.initializeApp();
        await _initLocalNotifications();
        await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        _initialized = true;
        await _refreshSub?.cancel();
        _refreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((token) {
          final active = _activeClient;
          if (active != null && active.connected && token.isNotEmpty) {
            active.send({'t': 'push.register', 'token': token});
          }
        });
      }
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty && client.connected) {
        client.send({'t': 'push.register', 'token': token});
      }
    } catch (error) {
      debugPrint('RDesk FCM init/sync skipped: $error');
    }
  }
}
