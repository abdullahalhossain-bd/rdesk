import 'dart:io' show Platform;
import 'dart:async';
import 'package:flutter/services.dart';

/// Bridge to Kotlin (MainActivity / RdAccessibilityService). All calls are no-ops off Android.
class Native {
  static const _ch = MethodChannel('rdesk/native');
  static const _location = EventChannel('rdesk/location');

  static Future<Map<String, dynamic>?> getLastLocation() async {
    if (!_ok) return null;
    final value = await _ch.invokeMethod<Object?>('getLastLocation');
    if (value is! Map) return null;
    return Map<String, dynamic>.from(value);
  }

  static Stream<Map<String, dynamic>> get locationUpdates => _location
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .map((event) => Map<String, dynamic>.from(event as Map));

  static Future<bool> requestTrustedPermissions(
    List<String> caps, {
    bool forUnattendedSetup = false,
    bool requestNotificationPermission = false,
  }) async {
    if (!_ok) return true;
    return await _ch.invokeMethod<bool>('requestTrustedPermissions', {
          'camera': caps.contains('camera'),
          'location': caps.contains('location'),
          'audio': caps.contains('audio'),
          'unattendedSetup': forUnattendedSetup,
          'requestNotificationPermission': requestNotificationPermission,
        }) ??
        false;
  }

  /// Checks already-granted Android permissions without showing a system prompt.
  static Future<bool> trustedPermissionsGranted(List<String> caps) async {
    if (!_ok) return true;
    return await _ch.invokeMethod<bool>('trustedPermissionsGranted', {
          'camera': caps.contains('camera'),
          'location': caps.contains('location'),
          'audio': caps.contains('audio'),
        }) ??
        false;
  }

  static Future<void> startLocationSharing() async {
    if (!_ok)
      throw UnsupportedError('Live location sharing is currently Android-only');
    await _ch.invokeMethod('startLocationSharing');
  }

  static Future<void> stopLocationSharing() async {
    if (_ok) await _ch.invokeMethod('stopLocationSharing');
  }

  static Future<void> setMicrophoneSharing(bool enabled) async {
    if (_ok)
      await _ch.invokeMethod('setMicrophoneSharing', {'enabled': enabled});
  }

  /// Keeps the location foreground-service type armed for a saved trusted
  /// grant. Enabling this must happen while Android permits foreground startup.
  static Future<void> setLocationPrepared(bool enabled) async {
    if (_ok)
      await _ch.invokeMethod('setLocationPrepared', {'enabled': enabled});
  }

  /// Verifies the location runtime permission and prepares location standby.
  static Future<void> prepareTrustedLocation() async {
    if (_ok) await _ch.invokeMethod('prepareTrustedLocation');
  }

  /// Prepares the microphone foreground-service type for trusted voice sessions.
  static Future<void> prepareTrustedAudio() async {
    if (_ok) await _ch.invokeMethod('prepareTrustedAudio');
  }

  static Future<void> setMicrophonePrepared(bool enabled) async {
    if (_ok) {
      await _ch.invokeMethod('setMicrophonePrepared', {'enabled': enabled});
    }
  }

  static Future<void> prepareTrustedCamera() async {
    if (_ok) await _ch.invokeMethod('prepareTrustedCamera');
  }

  static Future<void> setCameraPrepared(bool enabled) async {
    if (_ok) await _ch.invokeMethod('setCameraPrepared', {'enabled': enabled});
  }

  static Future<void> setCameraSharing(bool enabled) async {
    if (_ok) {
      await _ch.invokeMethod('setCameraSharing', {'enabled': enabled});
    }
  }

  static bool get _ok => Platform.isAndroid;

  static Future<bool> accessibilityEnabled() async =>
      _ok && (await _ch.invokeMethod<bool>('accessibilityEnabled') ?? false);
  static Future<void> openAccessibilitySettings() async {
    if (_ok) await _ch.invokeMethod('openAccessibilitySettings');
  }

  /// The native side ignores every input command unless this is true (set only while a
  /// session with the 'control' capability is running).
  static Future<void> startProjectionService() async {
    if (_ok) await _ch.invokeMethod('startProjectionService');
  }

  static Future<void> stopProjectionService() async {
    if (_ok) await _ch.invokeMethod('stopProjectionService');
  }

  static Future<void> setControlEnabled(bool v) async {
    if (_ok) await _ch.invokeMethod('setControlEnabled', {'v': v});
  }

  static Future<bool> tap(double x, double y) => _call('tap', {'x': x, 'y': y});
  static Future<bool> longPress(double x, double y) =>
      _call('longPress', {'x': x, 'y': y});
  static Future<bool> swipe(
          double x1, double y1, double x2, double y2, int ms) =>
      _call('swipe', {'x1': x1, 'y1': y1, 'x2': x2, 'y2': y2, 'ms': ms});
  static Future<bool> nav(String a) => _call('nav', {'a': a});
  static Future<bool> text(String s) => _call('text', {'s': s});

  static Future<bool> _call(String m, Map<String, Object?> a) async =>
      _ok && (await _ch.invokeMethod<bool>(m, a) ?? false);
}
