import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'native.dart';
import 'protocol.dart';
import 'push_service.dart';
import 'security_audit.dart';
import 'rtc_session.dart';
import 'signaling.dart';
import 'ui/viewer.dart';

class Peer {
  Peer(this.id, this.pub);

  final String id, pub;

  Json toJson() => {'id': id, 'pub': pub};

  factory Peer.fromJson(Json j) => Peer(j['id'] as String, j['pub'] as String);
}

class Recent {
  Recent(this.id, this.role, this.ts, this.caps, this.reason);

  final String id, role, reason;
  final int ts;
  final List<String> caps;

  Json toJson() => {
        'id': id,
        'role': role,
        'ts': ts,
        'caps': caps,
        'reason': reason,
      };

  factory Recent.fromJson(Json j) => Recent(
        j['id'] as String,
        j['role'] as String,
        j['ts'] as int,
        List<String>.from(j['caps'] as List),
        j['reason'] as String,
      );
}

class TrustedDevice {
  TrustedDevice({
    required this.peer,
    required this.name,
    required this.caps,
    required this.createdAt,
    required this.lastConnectedAt,
  });

  final Peer peer;
  final String name;
  final List<String> caps;
  final int createdAt;
  final int lastConnectedAt;

  TrustedDevice copyWith({int? lastConnectedAt, List<String>? caps}) =>
      TrustedDevice(
        peer: peer,
        name: name,
        caps: caps ?? this.caps,
        createdAt: createdAt,
        lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
      );

  Json toJson() => {
        'peer': peer.toJson(),
        'name': name,
        'caps': caps,
        'createdAt': createdAt,
        'lastConnectedAt': lastConnectedAt,
      };

  factory TrustedDevice.fromJson(Json json) => TrustedDevice(
        peer: Peer.fromJson(json['peer'] as Json),
        name: json['name'] as String,
        caps: List<String>.from(json['caps'] as List),
        createdAt: json['createdAt'] as int,
        lastConnectedAt: json['lastConnectedAt'] as int? ?? 0,
      );
}

class IncomingRequest {
  IncomingRequest(
    this.sessionId,
    this.fromId,
    this.fromPub,
    this.caps,
    this.trusted, {
    this.unattended = false,
  });

  final String sessionId, fromId, fromPub;
  final List<String> caps;
  final bool trusted;
  final bool unattended;
}

class PairPrompt {
  PairPrompt(this.peerId, this.peerPub, this.sas);

  final String peerId, peerPub, sas;
}

class AppState extends ChangeNotifier {
  static const _store = FlutterSecureStorage();

  // Signaling server is fixed internally. Users cannot change it.
  static const String _signalingServerUrl =
      'wss://rdesk-signaling.mda403159.workers.dev/ws';

  final navKey = GlobalKey<NavigatorState>();

  late DeviceIdentity identity;

  SignalingClient? sig;

  String get serverUrl => _signalingServerUrl;

  String status = 'offline'; // offline | connecting | online
  String? statusDetail;

  final paired = <Peer>[];
  final cameraConsents = <String>{};
  final trustedDevices = <String, TrustedDevice>{};
  final _pendingTrustGrants = <String, TrustedDevice>{};
  final _trustGrantTimers = <String, Timer>{};
  final _trustGrantStatusChecks = <String>{};
  final _trustGrantSetupInProgress = <String>{};
  final _pendingTrustRevocations = <String, Peer>{};
  Peer? activeUnattendedPeer;

  /// What other phones have allowed *this* phone to do, keyed like
  /// [trustedDevices]. [trustedDevices] is the opposite direction.
  final remoteGrants = <String, List<String>>{};
  final deviceNames = <String, String>{};
  bool onboardingDone = false;

  /// Permissions sent to the server and not yet confirmed.
  List<String>? pendingGrantCapsFor(String id, String pub) =>
      _pendingTrustGrants[_peerConsentKey(id, pub)]?.caps;
  List<String>? remoteGrantFor(String id, String pub) =>
      remoteGrants[_peerConsentKey(id, pub)];

  TrustedDevice? trustedDeviceFor(String id, String pub) =>
      trustedDevices[_peerConsentKey(id, pub)];

  String deviceDisplayName(Peer peer) {
    final key = _peerConsentKey(peer.id, peer.pub);
    final custom = deviceNames[key];
    if (custom != null && custom.trim().isNotEmpty) return custom.trim();
    return trustedDeviceFor(peer.id, peer.pub)?.name ??
        'Device ${formatId(peer.id)}';
  }

  String deviceDisplayNameById(String id) {
    final matches = paired.where((peer) => peer.id == id);
    if (matches.isNotEmpty) return deviceDisplayName(matches.first);
    return 'Device ${formatId(id)}';
  }

  Future<void> renameDevice(Peer peer, String newName) async {
    final trimmed = newName.trim();
    final key = _peerConsentKey(peer.id, peer.pub);
    if (trimmed.isEmpty) {
      deviceNames.remove(key);
    } else {
      deviceNames[key] = trimmed;
    }
    final existing = trustedDevices[key];
    if (existing != null) {
      trustedDevices[key] = TrustedDevice(
        peer: existing.peer,
        name: trimmed.isEmpty ? 'Device ${formatId(peer.id)}' : trimmed,
        caps: existing.caps,
        createdAt: existing.createdAt,
        lastConnectedAt: existing.lastConnectedAt,
      );
    }
    _log(
      'Renamed device ${peer.id} to ${trimmed.isEmpty ? 'default' : trimmed}',
      deviceId: peer.id,
    );
    notifyListeners();
    await _persist();
  }

  final recents = <Recent>[];
  final audit = <AuditEvent>[];
  bool get auditIntegrityValid => AuditEvent.verify(audit);

  IncomingRequest? incoming;
  PairPrompt? pairPrompt;
  String? pairCode;

  bool accessibilityOn = false;

  HostSession? host;
  ViewerSession? viewer;

  Timer? _retry;
  int _delay = 2;
  int _connectionGeneration = 0;
  bool _connecting = false;
  bool _disposed = false;
  Future<void> _persistQueue = Future<void>.value();
  Future<bool>? _trustedPermissionFlow;

  IncomingRequest? _accepted;
  List<String>? _acceptedCaps;
  String? _outgoingTarget;
  List<String> _outgoingCaps = const [];
  bool _outgoingEmbedded = false;
  bool _discardOutgoing = false;
  bool _viewerHasScreen = false;
  Route<void>? _viewerRoute;
  Timer? _outgoingTimeout;
  StreamSubscription<Json>? _sub;

  final _notices = StreamController<String>.broadcast();

  Stream<String> get notices => _notices.stream;

  // ---------- initialization ----------

  Future<void> init() async {
    // The identity seed is security-critical: never silently replace it if
    // secure storage is unavailable or unreadable.
    final seed =
        await _store.read(key: 'seed').timeout(const Duration(seconds: 8));

    if (seed == null) {
      identity = await DeviceIdentity.generate();
      await _store
          .write(key: 'seed', value: b64u(await identity.seed()))
          .timeout(const Duration(seconds: 8));
    } else {
      identity = await DeviceIdentity.fromSeed(unb64u(seed));
    }

    Future<String?> readRaw(String key) =>
        _store.read(key: key).timeout(const Duration(seconds: 5));

    List<T> parseList<T>(String key, String? raw, T Function(Json) factory) {
      try {
        final decoded = jsonDecode(raw ?? '[]');
        if (decoded is! List) {
          throw const FormatException('Expected a JSON array');
        }
        return decoded.map<T>((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Expected an object in JSON array');
          }
          return factory(item);
        }).toList();
      } catch (error) {
        _log(
            'Stored data "$key" could not be loaded; using safe defaults: $error');
        return <T>[];
      }
    }

    final results = await Future.wait<String?>([
      readRaw('paired').catchError((_) => null),
      readRaw('camera_consents').catchError((_) => null),
      readRaw('trusted_devices').catchError((_) => null),
      readRaw('pending_trust_revocations').catchError((_) => null),
      readRaw('remote_grants').catchError((_) => null),
      readRaw('recents').catchError((_) => null),
      readRaw('audit').catchError((_) => null),
      readRaw('device_names').catchError((_) => null),
      readRaw('onboarding_done').catchError((_) => null),
    ]);

    // Use explicit per-key recovery so a bad record cannot discard unrelated
    // trusted-device or audit state.
    try {
      paired.addAll(parseList<Peer>('paired', results[0], Peer.fromJson));
    } catch (_) {}
    try {
      final value = jsonDecode(results[1] ?? '[]');
      if (value is List) {
        cameraConsents.addAll(value.whereType<String>());
      } else {
        throw const FormatException('Expected a JSON array');
      }
    } catch (error) {
      _log('Stored camera consent data could not be loaded: $error');
    }
    try {
      final saved = jsonDecode(results[2] ?? '[]');
      if (saved is! List) throw const FormatException('Expected a JSON array');
      for (final item in saved) {
        if (item is Map<String, dynamic>) {
          try {
            final trusted = TrustedDevice.fromJson(item);
            trustedDevices[_peerConsentKey(trusted.peer.id, trusted.peer.pub)] =
                trusted;
          } catch (error) {
            _log('Skipped an invalid trusted-device record: $error');
          }
        }
      }
    } catch (error) {
      _log('Stored trusted devices could not be loaded: $error');
    }
    try {
      final saved = jsonDecode(results[3] ?? '[]');
      if (saved is! List) throw const FormatException('Expected a JSON array');
      for (final item in saved) {
        if (item is Map<String, dynamic>) {
          try {
            final peer = Peer.fromJson(item);
            _pendingTrustRevocations[_peerConsentKey(peer.id, peer.pub)] = peer;
          } catch (error) {
            _log('Skipped an invalid pending-revocation record: $error');
          }
        }
      }
    } catch (error) {
      _log('Pending trust revocations could not be loaded: $error');
    }
    try {
      final saved = jsonDecode(results[4] ?? '{}');
      if (saved is Map) {
        for (final entry in saved.entries) {
          if (entry.key is String && isValidGrantCapabilities(entry.value)) {
            remoteGrants[entry.key as String] =
                List<String>.from(entry.value as List);
          }
        }
      }
    } catch (error) {
      _log('Stored access from other devices could not be loaded: $error');
    }
    try {
      recents.addAll(parseList<Recent>('recents', results[5], Recent.fromJson));
    } catch (_) {}

    try {
      final savedAudit = jsonDecode(results[6] ?? '[]');
      if (savedAudit is! List) {
        throw const FormatException('Expected a JSON array');
      }
      if (savedAudit.isNotEmpty &&
          savedAudit.every((item) => item is Map<String, dynamic>)) {
        audit.addAll(savedAudit
            .take(200)
            .map((item) => AuditEvent.fromJson(item as Map<String, dynamic>)));
      } else {
        final legacy = <AuditEvent>[];
        for (var i = 0; i < savedAudit.length; i++) {
          final item = savedAudit[i];
          if (item is String) legacy.add(AuditEvent.legacy(item, i));
        }
        audit.addAll(AuditEvent.sealNewestFirst(legacy.take(200).toList()));
        if (legacy.isNotEmpty) unawaited(_persist());
      }
    } catch (error) {
      _log('Stored audit log could not be loaded: $error');
    }

    try {
      final saved = jsonDecode(results[7] ?? '{}');
      if (saved is Map) {
        for (final entry in saved.entries) {
          if (entry.key is String &&
              entry.value is String &&
              (entry.value as String).trim().isNotEmpty) {
            deviceNames[entry.key as String] = (entry.value as String).trim();
          }
        }
      }
    } catch (error) {
      _log('Stored device names could not be loaded: $error');
    }

    onboardingDone = results[8] == 'true';

    // Android's accessibility bridge is optional during startup. A slow or
    // unavailable platform channel must not hold startup or the first frame.
    unawaited(refreshAccessibility());

    // Signaling is intentionally background work; the UI is ready regardless
    // of network availability and retries are handled by connect().
    unawaited(connect());
  }

  Future<void> completeOnboarding() async {
    if (onboardingDone) return;
    onboardingDone = true;
    notifyListeners();
    try {
      await _store.write(key: 'onboarding_done', value: 'true');
    } catch (error) {
      _log('Could not persist onboarding status: $error');
    }
  }

  Future<void> resetOnboarding() async {
    onboardingDone = false;
    notifyListeners();
    try {
      await _store.write(key: 'onboarding_done', value: 'false');
    } catch (error) {
      _log('Could not reset onboarding status: $error');
    }
  }

  Future<void> refreshAccessibility() async {
    try {
      accessibilityOn = await Native.accessibilityEnabled()
          .timeout(const Duration(seconds: 3));
    } catch (error) {
      accessibilityOn = false;
      _log('Accessibility status unavailable during refresh: $error');
    }

    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Request missing Android runtime permissions once after the first UI frame.
  /// Later trusted-device setup checks OS state and points to Settings if denied.
  Future<void> requestInitialPermissionsOnce() async {
    try {
      await _ensureTrustedPermissionsForGrant(
        const ['camera', 'location', 'audio'],
      );
      await restoreTrustedStandby();
    } catch (error) {
      _log('Initial permission check failed: $error');
    }
  }

  Future<void> restoreTrustedStandby() async {
    final hasCameraGrant =
        trustedDevices.values.any((device) => device.caps.contains('camera'));
    final hasLocationGrant =
        trustedDevices.values.any((device) => device.caps.contains('location'));
    final hasAudioGrant =
        trustedDevices.values.any((device) => device.caps.contains('audio'));
    if (!hasCameraGrant) await Native.setCameraPrepared(false);
    if (!hasLocationGrant) await Native.setLocationPrepared(false);
    if (!hasAudioGrant) await Native.setMicrophonePrepared(false);

    if (hasCameraGrant) {
      try {
        if (await Native.trustedPermissionsGranted(const ['camera'])) {
          await Native.prepareTrustedCamera();
        } else {
          await Native.setCameraPrepared(false);
          _log(
              'Trusted camera standby unavailable: Android camera permission was revoked');
        }
      } catch (error) {
        _log('Trusted camera standby could not be restored: $error');
      }
    }
    if (hasLocationGrant) {
      try {
        if (await Native.trustedPermissionsGranted(const ['location'])) {
          await Native.prepareTrustedLocation();
        } else {
          await Native.setLocationPrepared(false);
          _log(
              'Trusted location standby unavailable: Android location permission was revoked');
        }
      } catch (error) {
        _log('Trusted location standby could not be restored: $error');
      }
    }
    if (hasAudioGrant) {
      try {
        if (await Native.trustedPermissionsGranted(const ['audio'])) {
          await Native.prepareTrustedAudio();
        } else {
          await Native.setMicrophonePrepared(false);
          _log(
              'Trusted voice standby unavailable: Android microphone permission was revoked');
        }
      } catch (error) {
        _log('Trusted voice standby could not be restored: $error');
      }
    }
  }

  Future<bool> _ensureTrustedPermissionsForGrant(List<String> caps) {
    final pending = _trustedPermissionFlow;
    if (pending != null) return pending;

    late final Future<bool> flow;
    flow = _ensureTrustedPermissionsImpl(caps).whenComplete(() {
      if (identical(_trustedPermissionFlow, flow)) {
        _trustedPermissionFlow = null;
      }
    });
    _trustedPermissionFlow = flow;
    return flow;
  }

  Future<bool> _ensureTrustedPermissionsImpl(List<String> caps) async {
    const runtimeCaps = {'camera', 'location', 'audio'};
    final required = caps.where(runtimeCaps.contains).toSet();
    if (required.isEmpty) return true;

    final missing = <String>[];
    for (final cap in required) {
      if (!await Native.trustedPermissionsGranted([cap])) missing.add(cap);
    }

    final attempted = <String>{};
    try {
      final decoded = jsonDecode(
        await _store.read(key: 'trusted_permission_attempted') ?? '[]',
      );
      if (decoded is List) attempted.addAll(decoded.whereType<String>());
    } catch (error) {
      _log('Trusted permission attempt history was unreadable: $error');
    }

    var historyChanged = false;
    for (final cap in required.where((cap) => !missing.contains(cap))) {
      historyChanged = attempted.add(cap) || historyChanged;
    }
    if (missing.isEmpty) {
      if (historyChanged) {
        await _store.write(
          key: 'trusted_permission_attempted',
          value: jsonEncode(attempted.toList()..sort()),
        );
      }
      return true;
    }

    final firstAttempt =
        missing.where((cap) => !attempted.contains(cap)).toList();
    final requestNotificationPermission =
        firstAttempt.isNotEmpty && !attempted.contains('notifications');
    if (firstAttempt.isNotEmpty) {
      attempted.addAll(firstAttempt);
      historyChanged = true;
    }
    if (requestNotificationPermission) {
      attempted.add('notifications');
      historyChanged = true;
    }
    if (historyChanged) {
      // Persist before opening Android's dialog so process recreation cannot
      // cause the same capability to be prompted repeatedly.
      await _store.write(
        key: 'trusted_permission_attempted',
        value: jsonEncode(attempted.toList()..sort()),
      );
    }
    if (firstAttempt.isNotEmpty) {
      try {
        await Native.requestTrustedPermissions(
          firstAttempt,
          forUnattendedSetup: true,
          requestNotificationPermission: requestNotificationPermission,
        );
      } catch (error) {
        // A channel/system failure is not a user denial. Allow a later retry.
        attempted.removeAll(firstAttempt);
        if (requestNotificationPermission) attempted.remove('notifications');
        await _store.write(
          key: 'trusted_permission_attempted',
          value: jsonEncode(attempted.toList()..sort()),
        );
        rethrow;
      }
    }

    final stillMissing = <String>[];
    for (final cap in required) {
      if (!await Native.trustedPermissionsGranted([cap])) stillMissing.add(cap);
    }
    if (stillMissing.isNotEmpty) {
      _notices.add(
        'Missing ${stillMissing.join(', ')} permission. Enable it in Android Settings; RDesk will not repeat the same system prompt.',
      );
      if (!_disposed) notifyListeners();
      return false;
    }
    return true;
  }

  // ---------- persistence ----------

  String _peerConsentKey(String id, String pub) => '$id:$pub';

  bool hasCameraConsent(String id, String pub) =>
      cameraConsents.contains(_peerConsentKey(id, pub));

  Future<void> revokeCameraConsent(Peer peer) async {
    cameraConsents.remove(_peerConsentKey(peer.id, peer.pub));
    await _persist();
    _log('Revoked remembered camera permission for ${peer.id}');
    notifyListeners();
  }

  Future<void> _persist() {
    // Capture a consistent snapshot now, then serialize writes. This prevents
    // overlapping persistence calls from completing out of order and restoring
    // stale device/history state.
    final pairedJson = jsonEncode(paired.map((p) => p.toJson()).toList());
    final consentJson = jsonEncode(cameraConsents.toList());
    final trustedJson = jsonEncode(
      trustedDevices.values.map((device) => device.toJson()).toList(),
    );
    final pendingRevocationsJson = jsonEncode(
      _pendingTrustRevocations.values.map((peer) => peer.toJson()).toList(),
    );
    final remoteGrantsJson = jsonEncode(remoteGrants);
    final deviceNamesJson = jsonEncode(deviceNames);
    final recentsJson = jsonEncode(
      recents.take(50).map((r) => r.toJson()).toList(),
    );
    final auditJson = jsonEncode(
      audit.take(200).map((event) => event.toJson()).toList(),
    );

    _persistQueue = _persistQueue.catchError((_) {}).then((_) async {
      await _store.write(key: 'paired', value: pairedJson);
      await _store.write(key: 'camera_consents', value: consentJson);
      await _store.write(key: 'trusted_devices', value: trustedJson);
      await _store.write(
        key: 'pending_trust_revocations',
        value: pendingRevocationsJson,
      );
      await _store.write(key: 'remote_grants', value: remoteGrantsJson);
      await _store.write(key: 'device_names', value: deviceNamesJson);
      await _store.write(key: 'recents', value: recentsJson);
      await _store.write(key: 'audit', value: auditJson);
    });
    return _persistQueue;
  }

  void _log(String message, {String? deviceId, String? sessionId}) {
    final lower = message.toLowerCase();
    final type = lower.contains('crash') ||
            lower.contains('exception') ||
            lower.contains('stack trace')
        ? 'crash'
        : lower.contains('pair')
            ? 'pairing'
            : lower.contains('camera')
                ? 'camera_permission'
                : lower.contains('session') || lower.contains('connected to ')
                    ? 'session'
                    : lower.contains('signaling')
                        ? 'connection'
                        : lower.contains('permission')
                            ? 'permission'
                            : lower.contains('device')
                                ? 'device'
                                : 'activity';
    final outcome = lower.contains('failed') ||
            lower.contains('declined') ||
            lower.contains('rejected') ||
            lower.contains('revoked') ||
            lower.contains('crash') ||
            lower.contains('exception') ||
            lower.contains('error') ||
            lower.contains('timeout') ||
            lower.contains('denied') ||
            lower.contains('unauthorized') ||
            lower.contains('bad_signature') ||
            lower.contains('connection_lost') ||
            lower.contains('signaling_lost') ||
            lower.contains('invalid') ||
            lower.contains('malformed') ||
            lower.contains('unavailable')
        ? 'warning'
        : lower.contains('removed') || lower.contains('ended')
            ? 'notice'
            : 'success';
    final idMatch = RegExp(r'\b[0-9]{9}\b').firstMatch(message);
    final now = DateTime.now();
    final event = AuditEvent(
      id: '${now.microsecondsSinceEpoch}-${audit.length}',
      timestamp: now.millisecondsSinceEpoch,
      type: type,
      outcome: outcome,
      detail: message,
      deviceId: deviceId ?? idMatch?.group(0),
      sessionId: sessionId,
    );
    // Security audit is intentionally error/warning-only.
    // Successful and routine activity belongs in the regular activity history.
    if (outcome != 'warning') return;
    final previousHash = audit.isEmpty ? '' : audit.first.hash;
    audit.insert(0, event.sealed(previousHash));
    if (audit.length > 200) {
      audit.removeRange(200, audit.length);
      final retained = AuditEvent.sealNewestFirst(audit);
      audit
        ..clear()
        ..addAll(retained);
    }
    unawaited(_persist());
    if (!_disposed) notifyListeners();
  }

  /// Persist an uncaught application error with its stack trace for diagnosis.
  Future<void> recordCrash(Object error, StackTrace stack,
      {String source = 'Flutter'}) async {
    final stackText = stack.toString();
    final detail = '[$source] Application crash/error: $error\nStack trace:\n'
        '${stackText.length > 7000 ? stackText.substring(0, 7000) : stackText}';
    _log(detail);
    try {
      await _persist();
    } catch (_) {
      // A crash logger must never cause a second uncaught exception.
    }
  }

  // ---------- signaling connection ----------

  Future<void> connect() async {
    if (_disposed || _connecting || status == 'online') {
      return;
    }

    _retry?.cancel();
    _retry = null;

    _connecting = true;

    final generation = ++_connectionGeneration;
    final client = SignalingClient(identity);

    status = 'connecting';
    statusDetail = null;
    notifyListeners();

    // Listen before the handshake so an immediate server close cannot be missed.
    await _sub?.cancel();
    sig = client;
    _sub = client.events.listen(
      (message) {
        if (_disposed ||
            generation != _connectionGeneration ||
            !identical(sig, client)) return;
        _onEvent(message);
      },
      onError: (Object error) {
        if (_disposed || generation != _connectionGeneration) return;
        statusDetail = 'Signaling stream error: $error';
        _handleConnectionClosed();
      },
      onDone: () {
        if (_disposed || generation != _connectionGeneration) return;
        _handleConnectionClosed();
      },
    );

    try {
      await client.connect(Uri.parse(_signalingServerUrl));

      // Ignore a connection that became outdated or closed during the handshake.
      if (_disposed || generation != _connectionGeneration) {
        await client.close();
        return;
      }
      if (!client.connected || client.deviceId == null) {
        throw StateError(
            'Signaling handshake ended without an authenticated device ID');
      }

      status = 'online';
      statusDetail = null;
      _delay = 2;

      _log('Connected to signaling server (device ${client.deviceId})');
      unawaited(PushService.syncToken(client));
      // Deliver revocations before querying authoritative status, so an old
      // grant cannot briefly reappear while its revoke is still queued.
      await _flushPendingTrustRevocations();
      for (final peer in paired) {
        try {
          client.requestTrustStatus(peer.id, peer.pub);
        } catch (error) {
          _log('Could not refresh trusted access for ${peer.id}: $error',
              deviceId: peer.id);
        }
      }
    } catch (e) {
      if (!_disposed && generation == _connectionGeneration) {
        status = 'offline';
        statusDetail = e.toString();

        _log('Signaling connection failed: $e');
        _scheduleRetry();
      }

      if (identical(sig, client)) {
        sig = null;
        final failedSub = _sub;
        _sub = null;
        try {
          await failedSub?.cancel();
        } catch (_) {}
      }
      try {
        await client.close();
      } catch (_) {
        // Ignore cleanup errors.
      }
    } finally {
      _connecting = false;

      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  void _handleConnectionClosed() {
    if (_disposed) return;

    // Detach the old connection immediately. Otherwise a dead WebSocket and
    // its event subscription can survive while the retry creates a new client.
    final oldClient = sig;
    final oldSub = _sub;
    sig = null;
    _sub = null;

    status = 'offline';
    statusDetail ??= 'Connection lost. Reconnecting...';

    final oldHost = host;
    final oldViewer = viewer;
    _accepted = null;
    _acceptedCaps = null;
    _outgoingTarget = null;
    _outgoingCaps = const [];
    incoming = null;
    pairPrompt = null;
    pairCode = null;

    _scheduleRetry();
    if (!_disposed) notifyListeners();

    // Active RTC sessions are bound to the old signaling client. End them
    // locally instead of leaving a stale "connected" UI after reconnect.
    unawaited(() async {
      await oldHost?.end('signaling_lost', notifyPeer: false);
      await oldViewer?.end('signaling_lost', notifyPeer: false);
      try {
        await oldSub?.cancel();
      } catch (_) {}
      try {
        await oldClient?.close();
      } catch (_) {}
    }());
  }

  void _scheduleRetry() {
    if (_disposed || _retry != null) return;

    final waitSeconds = _delay;

    _retry = Timer(
      Duration(seconds: waitSeconds),
      () {
        _retry = null;
        unawaited(connect());
      },
    );

    _delay = (_delay * 2).clamp(2, 30);
  }

  // Manual disconnect is retained for internal use.
  // It does not automatically reconnect after being called.
  Future<void> disconnect() async {
    _retry?.cancel();
    _retry = null;
    for (final timer in _trustGrantTimers.values) {
      timer.cancel();
    }
    _trustGrantTimers.clear();
    _trustGrantStatusChecks.clear();

    _connectionGeneration++;

    final oldHost = host;
    final oldViewer = viewer;
    _accepted = null;
    _acceptedCaps = null;
    _outgoingTarget = null;
    _outgoingCaps = const [];
    incoming = null;

    await oldHost?.end('disconnected_by_user', notifyPeer: false);
    await oldViewer?.end('disconnected_by_user', notifyPeer: false);

    await _sub?.cancel();
    _sub = null;

    final oldClient = sig;
    sig = null;

    try {
      await oldClient?.close();
    } catch (_) {
      // Ignore cleanup errors.
    }

    status = 'offline';
    statusDetail = 'Disconnected';

    if (!_disposed) {
      notifyListeners();
    }
  }

  // ---------- pairing ----------

  void startPairOffer() {
    if (status == 'online') {
      sig?.pairOffer();
    }
  }

  void claimPair(String id, String code) {
    final target = id.replaceAll(RegExp(r'\D'), '');

    if (status == 'online') {
      sig?.pairClaim(target, code.trim());
    }
  }

  void answerPair(bool ok) {
    final p = pairPrompt;
    if (p == null) return;

    sig?.pairConfirm(p.peerId, ok);

    if (!ok) {
      pairPrompt = null;
      _log('Pairing with ${p.peerId} declined');
    }

    notifyListeners();
  }

  /// Saves the permissions a paired device has on this phone. Removed
  /// permissions take effect here immediately; added ones once the server
  /// confirms. An empty selection revokes the trust.
  Future<void> grantUnattended(
    Peer peer,
    List<String> caps, {
    required String name,
  }) async {
    final key = _peerConsentKey(peer.id, peer.pub);
    if (!paired.any((item) => item.id == peer.id && item.pub == peer.pub)) {
      _notices.add('Pair this device before changing its permissions');
      return;
    }
    final approved = [...caps.toSet()];
    if (approved.isEmpty) {
      await revokeUnattended(peer);
      return;
    }
    if (sig == null || status != 'online') {
      _notices.add('Connect to the signaling server before changing access');
      return;
    }
    if (_trustGrantSetupInProgress.contains(key)) {
      _notices.add('These permissions are still being saved');
      return;
    }
    if (!isValidGrantCapabilities(approved)) {
      _notices.add('Invalid permission selection');
      return;
    }
    final current = trustedDevices[key];
    if (current != null) {
      final kept = current.caps.where(approved.contains).toList();
      if (kept.length != current.caps.length) {
        await _narrowGrant(key, current, kept);
      }
    }
    _trustGrantSetupInProgress.add(key);
    try {
      final permissionsGranted =
          await _ensureTrustedPermissionsForGrant(approved);
      if (!permissionsGranted) return;
      // A queued revoke from earlier must not undo this newer approval.
      _pendingTrustRevocations.remove(key);
      if (approved.contains('camera')) await Native.prepareTrustedCamera();
      if (approved.contains('location')) await Native.prepareTrustedLocation();
      if (approved.contains('audio')) await Native.prepareTrustedAudio();
      final signature = await identity.sign(trustGrantMessage(
        identity.deviceId,
        identity.pub,
        peer.id,
        peer.pub,
        approved,
      ));
      _pendingTrustGrants[key] = TrustedDevice(
        peer: peer,
        name: name.trim().isEmpty ? 'Device ${formatId(peer.id)}' : name.trim(),
        caps: List.unmodifiable(approved),
        createdAt: DateTime.now().millisecondsSinceEpoch,
        lastConnectedAt: 0,
      );
      _cancelTrustGrantTimer(key);
      _trustGrantTimers[key] = Timer(const Duration(seconds: 15), () {
        _trustGrantTimers.remove(key);
        if (_disposed || !_pendingTrustGrants.containsKey(key)) return;
        _trustGrantStatusChecks.add(key);
        _log('Trusted-access grant acknowledgement timed out',
            deviceId: peer.id);
        _notices.add(
            'No confirmation received yet. Checking the saved access status...');
        try {
          sig?.requestTrustStatus(peer.id, peer.pub);
        } catch (error) {
          _log('Could not verify timed-out trust grant: $error',
              deviceId: peer.id);
        }
        if (!_disposed) notifyListeners();
      });
      sig!.send({
        't': 'trust.grant',
        'peerId': peer.id,
        'peerPub': peer.pub,
        'caps': approved,
        'name': name.trim(),
        'sig': signature,
      });
      _notices.add('Saving permissions...');
    } catch (error) {
      _pendingTrustGrants.remove(key);
      _cancelTrustGrantTimer(key);
      if (!trustedDevices.values
          .any((device) => device.caps.contains('camera'))) {
        unawaited(Native.setCameraPrepared(false));
      }
      if (!trustedDevices.values
          .any((device) => device.caps.contains('location'))) {
        unawaited(Native.setLocationPrepared(false));
      }
      if (!trustedDevices.values
          .any((device) => device.caps.contains('audio'))) {
        unawaited(Native.setMicrophonePrepared(false));
      }
      _log('Unattended access grant failed: $error', deviceId: peer.id);
      _notices.add('Could not save permissions: $error');
    } finally {
      _trustGrantSetupInProgress.remove(key);
    }
    notifyListeners();
  }

  Future<void> _narrowGrant(
    String key,
    TrustedDevice current,
    List<String> kept,
  ) async {
    if (kept.isEmpty) {
      trustedDevices.remove(key);
    } else {
      trustedDevices[key] = current.copyWith(caps: kept);
    }
    final active = activeUnattendedPeer;
    final session = host;
    if (session != null &&
        active != null &&
        _peerConsentKey(active.id, active.pub) == key &&
        !isAllowedByGrant(session.caps, kept)) {
      await session.end('trust_revoked');
    }
    await restoreTrustedStandby();
    await _persist();
    if (!_disposed) notifyListeners();
  }

  Future<void> revokeUnattended(Peer peer) async {
    final key = _peerConsentKey(peer.id, peer.pub);
    trustedDevices.remove(key);
    if (!trustedDevices.values
        .any((device) => device.caps.contains('camera'))) {
      unawaited(Native.setCameraPrepared(false));
    }
    if (!trustedDevices.values
        .any((device) => device.caps.contains('location'))) {
      unawaited(Native.setLocationPrepared(false));
    }
    if (!trustedDevices.values.any((device) => device.caps.contains('audio'))) {
      unawaited(Native.setMicrophonePrepared(false));
    }
    _pendingTrustGrants.remove(key);
    _cancelTrustGrantTimer(key);
    _trustGrantStatusChecks.remove(key);
    _pendingTrustRevocations[key] = peer;
    await _persist();
    await _sendTrustRevoke(peer);
    _log('Revoked unattended access for ${peer.id}', deviceId: peer.id);
    notifyListeners();
  }

  void _cancelTrustGrantTimer(String key) {
    _trustGrantTimers.remove(key)?.cancel();
  }

  Future<void> _sendTrustRevoke(Peer peer) async {
    if (sig == null || status != 'online') return;
    try {
      final signature = await identity.sign(trustRevokeMessage(
        identity.deviceId,
        identity.pub,
        peer.id,
        peer.pub,
      ));
      sig?.send({
        't': 'trust.revoke',
        'peerId': peer.id,
        'peerPub': peer.pub,
        'sig': signature,
      });
    } catch (error) {
      _log('Trust revocation delivery failed: $error', deviceId: peer.id);
    }
  }

  Future<void> _flushPendingTrustRevocations() async {
    for (final peer in _pendingTrustRevocations.values.toList()) {
      await _sendTrustRevoke(peer);
    }
  }

  Future<void> removePaired(Peer p) async {
    await revokeUnattended(p);
    paired.removeWhere((x) => x.id == p.id && x.pub == p.pub);
    remoteGrants.remove(_peerConsentKey(p.id, p.pub));
    deviceNames.remove(_peerConsentKey(p.id, p.pub));
    cameraConsents.remove(_peerConsentKey(p.id, p.pub));
    sig?.send({'t': 'pair.remove', 'peer': p.id});
    _log('Removed paired device ${p.id}');
    notifyListeners();
    await _persist();
  }

  // ---------- sessions ----------

  /// [embedded] keeps the current page instead of opening the viewer screen.
  void connectTo(String id, List<String> caps, {bool embedded = false}) {
    final target = id.replaceAll(RegExp(r'\D'), '');

    if (sig == null || status != 'online') {
      _notices.add('Not connected to the signaling server');
      return;
    }

    if (!RegExp(r'^\d{9}$').hasMatch(target)) {
      _notices.add('Enter a 9-digit device ID');
      return;
    }
    if (!isValidCapabilities(caps)) {
      _notices.add('Select valid permissions (screen or camera is required)');
      return;
    }
    if (_outgoingTarget != null || host != null || viewer != null) {
      _notices.add('A connection request or session is already active');
      return;
    }
    _outgoingTarget = target;
    _outgoingCaps = List.unmodifiable(caps.toSet());
    _outgoingEmbedded = embedded;
    _discardOutgoing = false;
    // The server drops unanswered requests after 90 s without telling us.
    _outgoingTimeout?.cancel();
    _outgoingTimeout = Timer(const Duration(seconds: 95), () {
      if (_disposed || _outgoingTarget != target) return;
      _clearOutgoing();
      _notices.add('The other device did not answer');
      notifyListeners();
    });
    try {
      sig!.requestSession(target, _outgoingCaps);
    } catch (error) {
      _clearOutgoing();
      _notices.add('Could not send connection request: $error');
      notifyListeners();
      return;
    }

    if (!embedded) _notices.add('Connecting to the other device...');
    notifyListeners();
  }

  String? get outgoingTarget => _outgoingTarget;

  /// Ends the in-page session (or abandons its pending request).
  Future<void> closeEmbedded(String id) async {
    if (_outgoingTarget == id && _outgoingEmbedded) _discardOutgoing = true;
    final session = viewer;
    if (session != null && viewerPeerId == id && !_viewerHasScreen) {
      await session.end('ended_by_user');
    }
  }

  String? viewerPeerId;

  void _clearOutgoing() {
    _outgoingTimeout?.cancel();
    _outgoingTimeout = null;
    _outgoingTarget = null;
    _outgoingCaps = const [];
    _outgoingEmbedded = false;
    _discardOutgoing = false;
  }

  /// Asks the server what [peer] allows us, and what we allow [peer].
  void refreshTrust(Peer peer) {
    if (status != 'online') return;
    try {
      sig?.requestTrustStatus(peer.id, peer.pub);
    } catch (error) {
      _log('Could not refresh trusted access: $error', deviceId: peer.id);
    }
  }

  void acceptIncoming(List<String> caps, {bool rememberCamera = false}) {
    final request = incoming;
    if (request == null) return;

    // Camera and screen/control are independent approved capabilities. The owner
    // still explicitly accepts each incoming session before any capture starts.
    final approvedCaps = caps.toSet();
    if (approvedCaps.isEmpty ||
        approvedCaps.any((cap) => !request.caps.contains(cap)) ||
        !isValidCapabilities(approvedCaps.toList())) {
      _notices.add('Invalid permission selection');
      return;
    }

    if (approvedCaps.contains('camera') && rememberCamera && request.trusted) {
      cameraConsents.add(_peerConsentKey(request.fromId, request.fromPub));
      unawaited(_persist());
      _log('Remembered camera permission for paired device ${request.fromId}');
    }

    _accepted = request;
    _acceptedCaps = List.unmodifiable(approvedCaps);
    incoming = null;

    sig?.accept(request.sessionId, _acceptedCaps!);

    _log(
      'Accepted ${request.fromId} with ${approvedCaps.join(',')}',
    );

    notifyListeners();
  }

  void rejectIncoming() {
    final request = incoming;
    if (request == null) return;

    incoming = null;
    sig?.reject(request.sessionId);

    _log('Rejected ${request.fromId}',
        deviceId: request.fromId, sessionId: request.sessionId);
    notifyListeners();
  }

  void _addRecent(
    String id,
    String role,
    List<String> caps,
    String reason,
  ) {
    recents.insert(
      0,
      Recent(
        id,
        role,
        DateTime.now().millisecondsSinceEpoch,
        caps,
        reason,
      ),
    );

    if (recents.length > 50) {
      recents.removeRange(50, recents.length);
    }

    _log('Session ($role) with $id ended: $reason');
    unawaited(_persist());
    notifyListeners();
  }

  // ---------- signaling events ----------

  void _onEvent(Json message) {
    if (_disposed) return;

    switch (message['t']) {
      case 'closed':
        _handleConnectionClosed();

      case 'pair.code':
        pairCode = message['code'] as String;

      case 'pair.done':
        final peer = message['peer'];
        if (peer is! Json ||
            !isValidDeviceIdentity(peer['deviceId'], peer['pub'])) {
          _log('Pairing failed: invalid peer identity from signaling server');
          break;
        }
        final peerId = peer['deviceId'] as String;
        final peerPub = peer['pub'] as String;
        pairPrompt = PairPrompt(peerId, peerPub, sas(identity.pub, peerPub));

      case 'pair.confirmed':
        final id = message['peer'] as String;
        final prompt = pairPrompt;

        if (prompt != null &&
            prompt.peerId == id &&
            isValidDeviceIdentity(id, prompt.peerPub)) {
          paired.removeWhere((p) => p.id == id);
          paired.add(Peer(id, prompt.peerPub));

          pairPrompt = null;

          _log('Paired with $id');
          unawaited(_persist());
          _notices.add('Paired with ${formatId(id)}');
          refreshTrust(Peer(id, prompt.peerPub));
        }

      case 'pair.rejected':
        _log('Pairing rejected by peer');
        pairPrompt = null;
        _notices.add('The other device declined pairing');

      case 'pair.failed':
        _log('Pairing failed: wrong or expired code');
        _notices.add(
          'Pairing failed (wrong or expired code)',
        );

      case 'pair.removed':
        paired.removeWhere((p) => p.id == message['peer']);
        remoteGrants
            .removeWhere((key, _) => key.startsWith('${message['peer']}:'));
        cameraConsents
            .removeWhere((key) => key.startsWith('${message['peer']}:'));
        trustedDevices
            .removeWhere((key, value) => value.peer.id == message['peer']);
        if (!trustedDevices.values
            .any((device) => device.caps.contains('camera'))) {
          unawaited(Native.setCameraPrepared(false));
        }
        if (!trustedDevices.values
            .any((device) => device.caps.contains('location'))) {
          unawaited(Native.setLocationPrepared(false));
        }
        if (!trustedDevices.values
            .any((device) => device.caps.contains('audio'))) {
          unawaited(Native.setMicrophonePrepared(false));
        }
        final removedGrantKeys = _pendingTrustGrants.entries
            .where((entry) => entry.value.peer.id == message['peer'])
            .map((entry) => entry.key)
            .toList();
        for (final key in removedGrantKeys) {
          _pendingTrustGrants.remove(key);
          _cancelTrustGrantTimer(key);
          _trustGrantStatusChecks.remove(key);
        }
        _pendingTrustRevocations
            .removeWhere((key, value) => value.id == message['peer']);
        unawaited(_persist());

      case 'trust.status.changed':
        final changedId = message['peerId'];
        final changedPub = message['peerPub'];
        if (changedId is String &&
            changedPub is String &&
            paired.any((p) => p.id == changedId && p.pub == changedPub)) {
          refreshTrust(Peer(changedId, changedPub));
        }

      case 'trust.status.result':
        if (message['direction'] == 'remote') {
          final peerId = message['peerId'];
          final peerPub = message['peerPub'];
          if (peerId is String &&
              peerPub is String &&
              paired.any((p) => p.id == peerId && p.pub == peerPub)) {
            final key = _peerConsentKey(peerId, peerPub);
            final caps = message['caps'];
            if (message['granted'] == true && isValidGrantCapabilities(caps)) {
              remoteGrants[key] = List<String>.from(caps as List);
            } else {
              remoteGrants.remove(key);
            }
            unawaited(_persist());
            notifyListeners();
          }
        } else if (message['direction'] == 'local') {
          final peerId = message['peerId'];
          final peerPub = message['peerPub'];
          if (peerId is String &&
              peerPub is String &&
              isValidDeviceIdentity(peerId, peerPub) &&
              paired.any((peer) => peer.id == peerId && peer.pub == peerPub)) {
            final key = _peerConsentKey(peerId, peerPub);
            if (_pendingTrustRevocations.containsKey(key)) {
              if (message['granted'] == true) {
                unawaited(_sendTrustRevoke(Peer(peerId, peerPub)));
              }
              break;
            }
            final timedOutCheck = _trustGrantStatusChecks.remove(key);
            final pendingGrant = _pendingTrustGrants[key];
            if (message['granted'] == true) {
              final caps = message['caps'];
              if (!isValidGrantCapabilities(caps)) {
                _log(
                  'Revoking an invalid saved grant',
                  deviceId: peerId,
                );
                unawaited(revokeUnattended(Peer(peerId, peerPub)));
                if (timedOutCheck) {
                  _notices.add(
                      'The server has an invalid access grant; RDesk is revoking it.');
                }
                break;
              }
              // After a timeout the server copy is the answer, even if it
              // is the old one.
              if (pendingGrant != null &&
                  !timedOutCheck &&
                  (caps.length != pendingGrant.caps.length ||
                      !isCapabilitySubset(
                        List<String>.from(caps as List),
                        pendingGrant.caps,
                      ))) {
                _log(
                  'Server trust status does not match the pending permission selection',
                  deviceId: peerId,
                );
                break;
              }
              if (pendingGrant != null) {
                _pendingTrustGrants.remove(key);
                _cancelTrustGrantTimer(key);
              }
              final previous = trustedDevices[key];
              trustedDevices[key] = TrustedDevice(
                peer: Peer(peerId, peerPub),
                name: previous?.name ??
                    pendingGrant?.name ??
                    'Device ${formatId(peerId)}',
                // The choices saved on this phone win over a stale server copy.
                caps: (pendingGrant?.caps ?? previous?.caps) == null
                    ? List<String>.from(caps as List)
                    : List<String>.from(caps as List)
                        .where((pendingGrant?.caps ?? previous!.caps).contains)
                        .toList(),
                createdAt: message['createdAt'] is int
                    ? message['createdAt'] as int
                    : previous?.createdAt ??
                        pendingGrant?.createdAt ??
                        DateTime.now().millisecondsSinceEpoch,
                lastConnectedAt: message['lastConnectedAt'] is int
                    ? message['lastConnectedAt'] as int
                    : previous?.lastConnectedAt ?? 0,
              );
              if (timedOutCheck) {
                _notices.add(
                    'Unattended access was confirmed by the signaling server.');
              }
            } else {
              trustedDevices.remove(key);
              if (timedOutCheck) {
                _notices.add(
                    'The signaling server did not save this access grant. You can try again.');
              }
            }
            if (timedOutCheck) _pendingTrustGrants.remove(key);
            unawaited(_persist());
            unawaited(restoreTrustedStandby());
          }
        }

      case 'trust.grant.failed':
        final peerId = message['peerId'];
        final peerPub = message['peerPub'];
        if (peerId is String &&
            peerPub is String &&
            isValidDeviceIdentity(peerId, peerPub)) {
          final key = _peerConsentKey(peerId, peerPub);
          final pending = _pendingTrustGrants.remove(key);
          _cancelTrustGrantTimer(key);
          if (pending != null) {
            final code = message['code'] as String?;
            final reason = message['reason'] as String?;
            final detail = reason == null || reason.isEmpty
                ? _errorText(code)
                : '${_errorText(code)} (${reason.replaceAll('_', ' ')})';
            if (!trustedDevices.values
                .any((device) => device.caps.contains('camera'))) {
              unawaited(Native.setCameraPrepared(false));
            }
            if (!trustedDevices.values
                .any((device) => device.caps.contains('location'))) {
              unawaited(Native.setLocationPrepared(false));
            }
            if (!trustedDevices.values
                .any((device) => device.caps.contains('audio'))) {
              unawaited(Native.setMicrophonePrepared(false));
            }
            _log('Unattended access grant rejected: $detail', deviceId: peerId);
            _notices.add('Could not save permissions: $detail');
          }
        }

      case 'trust.granted':
        final peerId = message['peerId'];
        final peerPub = message['peerPub'];
        final caps = message['caps'];
        if (peerId is String &&
            peerPub is String &&
            caps is List &&
            isValidDeviceIdentity(peerId, peerPub) &&
            isValidGrantCapabilities(caps)) {
          final key = _peerConsentKey(peerId, peerPub);
          final pending = _pendingTrustGrants.remove(key);
          _cancelTrustGrantTimer(key);
          if (pending != null &&
              caps.length == pending.caps.length &&
              isCapabilitySubset(List<String>.from(caps), pending.caps) &&
              paired.any((p) => p.id == peerId && p.pub == peerPub)) {
            trustedDevices[key] = TrustedDevice(
              peer: pending.peer,
              name: pending.name,
              caps: List<String>.from(caps),
              createdAt: message['createdAt'] is int
                  ? message['createdAt'] as int
                  : pending.createdAt,
              lastConnectedAt: message['lastConnectedAt'] is int
                  ? message['lastConnectedAt'] as int
                  : 0,
            );
            unawaited(_persist());
            if (caps.contains('camera') ||
                caps.contains('location') ||
                caps.contains('audio')) {
              unawaited(restoreTrustedStandby());
            }
            _notices.add('Permissions saved for ${formatId(peerId)}');
          } else if (pending != null) {
            _log(
              'Rejected mismatched trusted-access acknowledgement',
              deviceId: peerId,
            );
            _notices.add(
                'The server returned an unexpected permission set. Access was not enabled locally.');
            if (!trustedDevices.values
                .any((device) => device.caps.contains('camera'))) {
              unawaited(Native.setCameraPrepared(false));
            }
            if (!trustedDevices.values
                .any((device) => device.caps.contains('location'))) {
              unawaited(Native.setLocationPrepared(false));
            }
            if (!trustedDevices.values
                .any((device) => device.caps.contains('audio'))) {
              unawaited(Native.setMicrophonePrepared(false));
            }
          }
        }

      case 'trust.revoked':
        final peerId = message['peerId'];
        final peerPub = message['peerPub'];
        if (peerId is String && peerPub is String) {
          final key = _peerConsentKey(peerId, peerPub);
          if (!_pendingTrustRevocations.containsKey(key)) {
            // The other phone revoked what it had allowed us.
            refreshTrust(Peer(peerId, peerPub));
            break;
          }
          trustedDevices.remove(key);
          if (!trustedDevices.values
              .any((device) => device.caps.contains('camera'))) {
            unawaited(Native.setCameraPrepared(false));
          }
          if (!trustedDevices.values
              .any((device) => device.caps.contains('location'))) {
            unawaited(Native.setLocationPrepared(false));
          }
          if (!trustedDevices.values
              .any((device) => device.caps.contains('audio'))) {
            unawaited(Native.setMicrophonePrepared(false));
          }
          _pendingTrustRevocations.remove(key);
          _pendingTrustGrants.remove(key);
          _cancelTrustGrantTimer(key);
          _trustGrantStatusChecks.remove(key);
          unawaited(_persist());
        }

      case 'session.incoming':
        final from = message['from'];
        final sessionId = message['sessionId'];
        final caps = message['caps'];
        if (from is! Json ||
            sessionId is! String ||
            !isValidDeviceIdentity(from['deviceId'], from['pub']) ||
            !isValidCapabilities(caps)) {
          _log(
              'Rejected incoming request: invalid peer identity or capabilities');
          break;
        }
        final id = from['deviceId'] as String;
        final pub = from['pub'] as String;
        if (host != null || viewer != null || incoming != null) {
          sig?.reject(sessionId);
          _log('Rejected incoming request while device is busy',
              deviceId: id, sessionId: sessionId);
          break;
        }
        final requestedCaps = List<String>.from(caps as List);
        final pairedPeer = paired.any((p) => p.id == id && p.pub == pub);
        final localGrant = trustedDevices[_peerConsentKey(id, pub)];
        if (pairedPeer &&
            localGrant != null &&
            !isAllowedByGrant(requestedCaps, localGrant.caps)) {
          sig?.reject(sessionId);
          _log(
            'Auto-rejected request from $id: permission disabled (${requestedCaps.join(', ')})',
            deviceId: id,
            sessionId: sessionId,
          );
          break;
        }
        final unattended = pairedPeer &&
            localGrant != null &&
            isAllowedByGrant(requestedCaps, localGrant.caps);
        incoming = IncomingRequest(
          sessionId,
          id,
          pub,
          requestedCaps,
          pairedPeer,
          unattended: unattended,
        );
        _log('Incoming request from $id${unattended ? ' (unattended)' : ''}',
            deviceId: id, sessionId: sessionId);
        if (unattended) {
          acceptIncoming(requestedCaps);
          _notices
              .add('Approved trusted unattended session from ${formatId(id)}');
        }

      case 'push.waking':
        final wakeId = message['to'];
        if (wakeId is String) {
          _clearOutgoing();
          _notices.add(
            'Sending wake-up notification to ${deviceDisplayNameById(wakeId)}. Tap Connect again in a few seconds.',
          );
        }

      case 'push.registered':
        break;

      case 'session.ended':
        final endedId = message['sessionId'];
        if (incoming?.sessionId == endedId) {
          incoming = null;
          _notices.add('The connection request expired');
        }
        final endReason = message['reason'] as String? ?? 'ended_by_peer';
        if (host?.sessionId == endedId) {
          unawaited(host!.end(endReason, notifyPeer: false));
        }
        if (viewer?.sessionId == endedId) {
          unawaited(viewer!.end(endReason, notifyPeer: false));
        }

      case 'session.started':
        final request = _accepted;
        final grantedRaw = message['caps'];
        final approved = _acceptedCaps ?? const <String>[];
        if (request != null &&
            request.sessionId == message['sessionId'] &&
            sig != null &&
            sig!.connected &&
            host == null &&
            viewer == null) {
          if (!isValidCapabilities(grantedRaw) ||
              grantedRaw.any((cap) => !approved.contains(cap))) {
            _accepted = null;
            _acceptedCaps = null;
            sig?.endSession(request.sessionId);
            _log(
                'Rejected session start: server granted unapproved capabilities',
                deviceId: request.fromId,
                sessionId: request.sessionId);
            break;
          }
          _accepted = null;
          _acceptedCaps = null;
          final granted = List<String>.from(grantedRaw as List);
          if (request.unattended) {
            final key = _peerConsentKey(request.fromId, request.fromPub);
            final saved = trustedDevices[key];
            if (saved == null ||
                !isAllowedByGrant(granted, saved.caps) ||
                message['unattended'] != true) {
              sig?.endSession(request.sessionId);
              _log(
                  'Rejected unattended session: local trust grant is missing or changed',
                  deviceId: request.fromId,
                  sessionId: request.sessionId);
              break;
            }
            trustedDevices[key] = saved.copyWith(
              lastConnectedAt: DateTime.now().millisecondsSinceEpoch,
            );
            activeUnattendedPeer = Peer(request.fromId, request.fromPub);
            unawaited(_persist());
          }

          final session = HostSession(
            sig!,
            identity,
            request.sessionId,
            request.fromPub,
            granted,
            (reason) => _hostEnded(
              request.fromId,
              granted,
              reason,
              request.sessionId,
            ),
            onDiagnostic: (message) => _log(
              message,
              deviceId: request.fromId,
              sessionId: request.sessionId,
            ),
          );

          host = session;
          session.start(message['turn'] as Json?);
        }

      case 'session.accepted':
        if (sig == null || !sig!.connected || host != null || viewer != null)
          return;
        final hostData = message['host'];
        final capsRaw = message['caps'];
        final sessionId = message['sessionId'];
        if (hostData is! Json ||
            sessionId is! String ||
            !isValidDeviceIdentity(hostData['deviceId'], hostData['pub']) ||
            !isValidCapabilities(capsRaw)) {
          _clearOutgoing();
          _log(
              'Rejected session acceptance: invalid host identity or capabilities');
          break;
        }
        final id = hostData['deviceId'] as String;
        final peerPub = hostData['pub'] as String;
        final pinnedPeers = paired.where((peer) => peer.id == id);
        final pinnedPub = pinnedPeers.isEmpty ? null : pinnedPeers.first.pub;
        if (_outgoingTarget == null ||
            id != _outgoingTarget ||
            !isPinnedPeerKeyAllowed(
                pinnedPub: pinnedPub, presentedPub: peerPub) ||
            capsRaw.any((cap) => !_outgoingCaps.contains(cap))) {
          _clearOutgoing();
          _log(
              'Rejected unsolicited or identity-mismatched session acceptance from $id',
              deviceId: id,
              sessionId: sessionId);
          break;
        }
        final caps = List<String>.from(capsRaw);
        final discard = _discardOutgoing;
        _clearOutgoing();
        if (discard) {
          sig!.endSession(sessionId);
          break;
        }

        final session = ViewerSession(
          sig!,
          identity,
          sessionId,
          peerPub,
          caps,
          (reason) => _viewerEnded(id, caps, reason, sessionId),
        );

        viewer = session;
        viewerPeerId = id;
        _viewerHasScreen = !_outgoingEmbedded;
        session.start(message['turn'] as Json?);

        if (_viewerHasScreen) {
          final route = MaterialPageRoute<void>(
            builder: (_) => ViewerScreen(
              session: session,
              peerId: id,
            ),
          );
          _viewerRoute = route;
          navKey.currentState?.push(route);
        }

        _log(
          'Connected to $id as viewer (${caps.join(',')})'
          '${pinnedPub == null ? ' (one-time, not paired)' : ' (trusted device)'}',
        );

      case 'session.rejected':
        _clearOutgoing();
        _log('Outgoing session request rejected');
        _notices.add(
          'The other device declined the connection',
        );

      case 'error':
        _clearOutgoing();
        _notices.add(
          _errorText(message['code'] as String?),
        );
    }

    if (!_disposed) {
      notifyListeners();
    }
  }

  String _errorText(String? code) => switch (code) {
        'unavailable' => 'Device is offline or the ID is wrong',
        'busy' => 'Device is busy in another session',
        'too_many_requests' => 'Too many attempts, wait a minute',
        'bad_caps' => 'Select valid permissions',
        'bad_trust' => 'The trusted-device request is invalid',
        'trust_revoked' => 'Unattended access was revoked',
        'bad_signature' => 'Security verification failed',
        _ => 'Error: $code',
      };

  // ---------- session callbacks ----------

  void _hostEnded(
    String peer,
    List<String> caps,
    String reason,
    String sessionId,
  ) {
    if (host?.sessionId != sessionId) return;
    host = null;
    _accepted = null;
    _acceptedCaps = null;
    if (activeUnattendedPeer?.id == peer) activeUnattendedPeer = null;

    _addRecent(peer, 'host', caps, reason);
    if (reason == 'camera_permission_denied_or_unavailable') {
      _notices.add(
          'Camera permission was denied or the camera is unavailable. No camera stream was shared.');
    } else if (reason == 'capture_denied') {
      _notices.add('Screen capture permission was denied.');
    } else if (reason != 'ended_by_user' &&
        reason != 'ended_by_peer' &&
        reason != 'capture_stopped') {
      _notices.add('Remote sharing ended: $reason');
    }
    if (!_disposed) notifyListeners();
  }

  void _viewerEnded(
    String peer,
    List<String> caps,
    String reason,
    String sessionId,
  ) {
    if (viewer?.sessionId != sessionId) return;
    viewer = null;
    viewerPeerId = null;

    final hadViewerScreen = _viewerHasScreen;
    _viewerHasScreen = false;
    final viewerRoute = _viewerRoute;
    _viewerRoute = null;
    if (hadViewerScreen && viewerRoute != null) {
      final nav = navKey.currentState;
      if (viewerRoute.isCurrent && (nav?.canPop() ?? false)) {
        nav!.maybePop();
      }
    }

    _addRecent(peer, 'viewer', caps, reason);

    if (reason == 'bad_signature') {
      _notices.add(
        'Security check failed: connection refused',
      );
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> endActive() async {
    await host?.end('ended_by_user');
    await viewer?.end('ended_by_user');
  }

  Future<void> stopUnattendedAccess() async {
    final peer = activeUnattendedPeer;
    if (peer != null) {
      await revokeUnattended(peer);
      await host?.end('trust_revoked');
      activeUnattendedPeer = null;
      notifyListeners();
    } else {
      await endActive();
    }
  }

  @override
  void dispose() {
    _disposed = true;

    _retry?.cancel();
    _retry = null;
    _outgoingTimeout?.cancel();
    for (final timer in _trustGrantTimers.values) {
      timer.cancel();
    }
    _trustGrantTimers.clear();

    _connectionGeneration++;

    unawaited(_sub?.cancel() ?? Future<void>.value());

    final oldClient = sig;
    sig = null;
    final oldHost = host;
    final oldViewer = viewer;
    host = null;
    viewer = null;
    _accepted = null;
    _acceptedCaps = null;
    _outgoingTarget = null;
    _outgoingCaps = const [];
    incoming = null;
    activeUnattendedPeer = null;

    if (oldHost != null) {
      unawaited(oldHost.end('app_disposed', notifyPeer: false));
    }
    if (oldViewer != null) {
      unawaited(oldViewer.end('app_disposed', notifyPeer: false));
    }
    if (oldClient != null) {
      unawaited(oldClient.close());
    }

    unawaited(_notices.close());

    super.dispose();
  }
}
