import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'native.dart';
import 'protocol.dart';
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

  TrustedDevice copyWith({int? lastConnectedAt}) => TrustedDevice(
        peer: peer,
        name: name,
        caps: caps,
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
  // Grants made by the remote owner to this device, refreshed from signaling.
  final remoteTrustedDevices = <String, TrustedDevice>{};
  final _pendingTrustGrants = <String, TrustedDevice>{};
  final _trustGrantSetupInProgress = <String>{};
  final _trustGrantTimers = <String, Timer>{};
  final _pendingTrustRevocations = <String, Peer>{};
  Peer? activeUnattendedPeer;

  TrustedDevice? trustedDeviceFor(String id, String pub) =>
      trustedDevices[_peerConsentKey(id, pub)];

  TrustedDevice? remoteTrustedDeviceFor(String id, String pub) =>
      remoteTrustedDevices[_peerConsentKey(id, pub)];

  bool isTrustGrantPending(String id, String pub) =>
      _pendingTrustGrants.containsKey(_peerConsentKey(id, pub));

  void _requestRemoteTrustStatuses() {
    if (sig == null || status != 'online') return;
    for (final peer in paired) {
      _requestRemoteTrustStatus(peer.id, peer.pub);
    }
  }

  void _requestRemoteTrustStatus(String peerId, String peerPub) {
    if (sig == null || status != 'online') return;
    sig!.send({
      't': 'trust.status',
      'peerId': peerId,
      'peerPub': peerPub,
    });
  }
  final recents = <Recent>[];
  final audit = <AuditEvent>[];
  String _auditAnchor = '';
  bool get auditIntegrityValid => AuditEvent.verify(audit, anchor: _auditAnchor);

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

  IncomingRequest? _accepted;
  List<String>? _acceptedCaps;
  String? _acceptingSessionId;
  String? _outgoingTarget;
  List<String> _outgoingCaps = const [];
  StreamSubscription<Json>? _sub;

  final _notices = StreamController<String>.broadcast();

  Stream<String> get notices => _notices.stream;

  // ---------- initialization ----------

  Future<void> init() async {
    final seed = await _store.read(key: 'seed');

    if (seed == null) {
      identity = await DeviceIdentity.generate();
      await _store.write(
        key: 'seed',
        value: b64u(await identity.seed()),
      );
    } else {
      identity = await DeviceIdentity.fromSeed(unb64u(seed));
    }

    List<T> load<T>(String value, T Function(Json) factory) {
      final decoded = jsonDecode(value) as List;
      return decoded.map((e) => factory(e as Json)).toList();
    }

    paired.addAll(
      load(
        await _store.read(key: 'paired') ?? '[]',
        Peer.fromJson,
      ),
    );

    cameraConsents.addAll(
      List<String>.from(
        jsonDecode(await _store.read(key: 'camera_consents') ?? '[]') as List,
      ),
    );

    final savedTrusted = jsonDecode(
      await _store.read(key: 'trusted_devices') ?? '[]',
    ) as List;
    for (final item in savedTrusted) {
      if (item is Json) {
        final trusted = TrustedDevice.fromJson(item);
        trustedDevices[_peerConsentKey(trusted.peer.id, trusted.peer.pub)] =
            trusted;
      }
    }
    final savedRevocations = jsonDecode(
      await _store.read(key: 'pending_trust_revocations') ?? '[]',
    ) as List;
    for (final item in savedRevocations) {
      if (item is Json) {
        final peer = Peer.fromJson(item);
        _pendingTrustRevocations[_peerConsentKey(peer.id, peer.pub)] = peer;
      }
    }

    recents.addAll(
      load(
        await _store.read(key: 'recents') ?? '[]',
        Recent.fromJson,
      ),
    );

    _auditAnchor = await _store.read(key: 'audit_anchor') ?? '';
    final savedAudit =
        jsonDecode(await _store.read(key: 'audit') ?? '[]') as List;
    if (savedAudit.isNotEmpty &&
        savedAudit.every((item) => item is Map<String, dynamic>)) {
      // Preserve stored hashes so tampering is detectable after app restart.
      audit.addAll(savedAudit
          .take(200)
          .map((item) => AuditEvent.fromJson(item as Map<String, dynamic>)));
    } else {
      // One-time migration from the previous String-only log format.
      _auditAnchor = '';
      final legacy = <AuditEvent>[];
      for (var i = 0; i < savedAudit.length; i++) {
        final item = savedAudit[i];
        if (item is String) legacy.add(AuditEvent.legacy(item, i));
      }
      audit.addAll(AuditEvent.sealNewestFirst(legacy.take(200).toList()));
      if (legacy.isNotEmpty) unawaited(_persist());
    }

    await refreshAccessibility();

    // Automatically connect every time the app starts.
    unawaited(connect());
  }

  Future<void> refreshAccessibility() async {
    accessibilityOn = await Native.accessibilityEnabled();

    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Re-arm the camera foreground service while the app is visible after a
  /// process restart. No runtime permission dialog is shown here.
  Future<void> restoreTrustedCameraStandby() async {
    final hasCameraGrant = trustedDevices.values.any(
      (device) => device.caps.contains('camera'),
    );
    if (!hasCameraGrant) {
      await Native.setCameraPrepared(false);
      return;
    }
    try {
      if (!await Native.trustedPermissionsGranted(const ['camera'])) {
        await Native.setCameraPrepared(false);
        _log('Trusted camera standby unavailable: Android camera permission was revoked');
        return;
      }
      await Native.prepareTrustedCamera();
    } catch (error) {
      _log('Trusted camera standby service could not be restored: $error');
    }
  }

  /// Request each Android runtime permission only on its first explicit
  /// unattended-access setup. Later grants only verify current OS state; a
  /// revoked permission must be restored from Android Settings, not re-prompted.
  Future<bool> _ensureTrustedPermissionsForGrant(List<String> caps) async {
    const runtimeCaps = {'camera', 'location', 'audio'};
    final required = caps.where(runtimeCaps.contains).toSet();
    if (required.isEmpty) return true;

    final missing = <String>[];
    for (final cap in required) {
      if (!await Native.trustedPermissionsGranted([cap])) {
        missing.add(cap);
      }
    }
    if (missing.isEmpty) return true;

    final attempted = Set<String>.from(
      jsonDecode(await _store.read(key: 'trusted_permission_attempted') ?? '[]')
          as List,
    );
    final firstAttempt = missing.where((cap) => !attempted.contains(cap)).toList();

    if (firstAttempt.isNotEmpty) {
      // Persist before opening Android's dialog so process recreation cannot
      // cause the same capability to be prompted repeatedly.
      attempted.addAll(firstAttempt);
      await _store.write(
        key: 'trusted_permission_attempted',
        value: jsonEncode(attempted.toList()..sort()),
      );
      await Native.requestTrustedPermissions(
        firstAttempt,
        forUnattendedSetup: true,
      );
    }

    final stillMissing = <String>[];
    for (final cap in required) {
      if (!await Native.trustedPermissionsGranted([cap])) {
        stillMissing.add(cap);
      }
    }
    if (stillMissing.isNotEmpty) {
      _notices.add(
        'Missing ${stillMissing.join(', ')} permission. Enable it in Android Settings; RDesk will not show the same system prompt again.',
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
    final recentsJson = jsonEncode(
      recents.take(50).map((r) => r.toJson()).toList(),
    );
    final auditJson = jsonEncode(
      audit.take(200).map((event) => event.toJson()).toList(),
    );
    final auditAnchor = _auditAnchor;

    _persistQueue = _persistQueue.catchError((_) {}).then((_) async {
      await _store.write(key: 'paired', value: pairedJson);
      await _store.write(key: 'camera_consents', value: consentJson);
      await _store.write(key: 'trusted_devices', value: trustedJson);
      await _store.write(
        key: 'pending_trust_revocations',
        value: pendingRevocationsJson,
      );
      await _store.write(key: 'recents', value: recentsJson);
      await _store.write(key: 'audit', value: auditJson);
      await _store.write(key: 'audit_anchor', value: auditAnchor);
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
      // Keep the hash of the evicted oldest event as the chain anchor. Do not
      // re-seal retained events: doing so would hide tampering across rollover.
      _auditAnchor = audit.removeLast().hash;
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
      _requestRemoteTrustStatuses();
      unawaited(_flushPendingTrustRevocations());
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

  Future<void> grantUnattended(
    Peer peer,
    List<String> caps, {
    required String name,
  }) async {
    final key = _peerConsentKey(peer.id, peer.pub);
    if (_pendingTrustGrants.containsKey(key) ||
        _trustGrantSetupInProgress.contains(key)) {
      _notices.add('Unattended access setup is already in progress');
      return;
    }
    if (!paired.any((item) => item.id == peer.id && item.pub == peer.pub)) {
      _notices.add('Pair this device before enabling unattended access');
      return;
    }
    if (sig == null || status != 'online') {
      _notices.add('Connect to the signaling server before changing access');
      return;
    }
    final approved = [...caps.toSet()];
    if (!isValidUnattendedCapabilities(approved)) {
      _notices.add(
        'Android requires a fresh system approval for every screen capture. Screen sharing and remote control cannot be granted as unattended access; choose camera, location, audio or files instead.',
      );
      return;
    }
    _trustGrantSetupInProgress.add(key);
    try {
      final permissionsGranted =
          await _ensureTrustedPermissionsForGrant(approved);
      if (!permissionsGranted) {
        _log(
          'Unattended access not enabled: required Android permission is missing',
          deviceId: peer.id,
        );
        return;
      }
      if (approved.contains('camera')) {
        // Start the camera-typed foreground service while this setup screen is
        // visible. It remains in transparent standby for later trusted requests.
        await Native.prepareTrustedCamera();
      }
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
      _trustGrantTimers.remove(key)?.cancel();
      _trustGrantTimers[key] = Timer(const Duration(seconds: 20), () {
        if (_pendingTrustGrants.remove(key) != null) {
          _log('Unattended access grant timed out waiting for server confirmation', deviceId: peer.id);
          _notices.add('The signaling server did not confirm unattended access. Check that the latest Worker is deployed and the device is online.');
          if (!trustedDevices.values.any((device) => device.caps.contains('camera'))) {
            unawaited(Native.setCameraPrepared(false));
          }
          notifyListeners();
        }
        _trustGrantTimers.remove(key);
      });
      sig!.send({
        't': 'trust.grant',
        'peerId': peer.id,
        'peerPub': peer.pub,
        'caps': approved,
        'name': name.trim(),
        'sig': signature,
      });
      _notices.add('Unattended access approval sent to the signaling server');
    } catch (error) {
      _pendingTrustGrants.remove(key);
      _trustGrantTimers.remove(key)?.cancel();
      if (!trustedDevices.values.any((device) => device.caps.contains('camera'))) {
        unawaited(Native.setCameraPrepared(false));
      }
      _log('Unattended access grant failed: $error', deviceId: peer.id);
      _notices.add('Could not enable unattended access: $error');
    } finally {
      _trustGrantSetupInProgress.remove(key);
    }
    notifyListeners();
  }

  Future<void> revokeUnattended(Peer peer) async {
    final key = _peerConsentKey(peer.id, peer.pub);
    trustedDevices.remove(key);
    if (!trustedDevices.values.any((device) => device.caps.contains('camera'))) {
      unawaited(Native.setCameraPrepared(false));
    }
    _pendingTrustGrants.remove(key);
    _trustGrantTimers.remove(key)?.cancel();
    _pendingTrustRevocations[key] = peer;
    await _persist();
    await _sendTrustRevoke(peer);
    _log('Revoked unattended access for ${peer.id}', deviceId: peer.id);
    notifyListeners();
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
    cameraConsents.remove(_peerConsentKey(p.id, p.pub));
    sig?.send({'t': 'pair.remove', 'peer': p.id});
    _log('Removed paired device ${p.id}');
    notifyListeners();
    await _persist();
  }

  // ---------- sessions ----------

  void connectTo(String id, List<String> caps) {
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
      _notices.add('Select at least one supported permission');
      return;
    }
    if (_outgoingTarget != null ||
        host != null ||
        viewer != null ||
        incoming != null ||
        _accepted != null ||
        _acceptingSessionId != null) {
      _notices.add('A connection request or session is already active');
      return;
    }
    _outgoingTarget = target;
    _outgoingCaps = List.unmodifiable(caps.toSet());
    try {
      sig!.requestSession(target, _outgoingCaps);
    } catch (error) {
      _outgoingTarget = null;
      _outgoingCaps = const [];
      _notices.add('Could not send connection request: $error');
      return;
    }

    final peer = paired.where((p) => p.id == target).firstOrNull;
    final remoteGrant =
        peer == null ? null : remoteTrustedDeviceFor(peer.id, peer.pub);
    final isTrustedUnattended = remoteGrant != null &&
        isValidUnattendedCapabilities(_outgoingCaps) &&
        isCapabilitySubset(_outgoingCaps, remoteGrant.caps);
    _notices.add(
      isTrustedUnattended
          ? 'Connecting to trusted device...'
          : 'Waiting for the other device to approve...',
    );
  }

  Future<void> acceptIncoming(List<String> caps,
      {bool rememberCamera = false}) async {
    final request = incoming;
    if (request == null || _acceptingSessionId != null) return;

    // The owner approves only a subset of the requested capabilities.
    final approvedCaps = caps.toSet();
    if (approvedCaps.isEmpty ||
        approvedCaps.any((cap) => !request.caps.contains(cap)) ||
        !isValidCapabilities(approvedCaps.toList())) {
      _notices.add('Invalid permission selection');
      return;
    }

    _acceptingSessionId = request.sessionId;
    notifyListeners();
    try {
      // A normal one-time session may request Android runtime permissions only
      // after the owner taps Accept. An unattended session must never trigger a
      // new OS prompt: it is allowed only while its saved grants remain valid.
      if (approvedCaps.contains('control')) {
        accessibilityOn = await Native.accessibilityEnabled();
        if (!accessibilityOn) {
          approvedCaps.remove('control');
          _notices.add(
            'RDesk Accessibility is off. This session will be accepted as screen-view only; enable Accessibility in Security before requesting remote control.',
          );
        }
      }

      final permissionsGranted = request.unattended
          ? await Native.trustedPermissionsGranted(approvedCaps.toList())
          : await Native.requestTrustedPermissions(approvedCaps.toList());

      if (!permissionsGranted) {
        if (request.unattended) {
          if (incoming?.sessionId == request.sessionId) incoming = null;
          sig?.reject(request.sessionId);
          _log(
            'Rejected unattended session: a previously granted Android permission is no longer available',
            deviceId: request.fromId,
            sessionId: request.sessionId,
          );
          _notices.add(
            'Trusted session stopped: a required Android permission was revoked. Re-enable it in Settings and update trusted access.',
          );
        } else {
          _notices.add(
            'Required Android permission was not granted. The connection was not accepted.',
          );
        }
        return;
      }

      // The request may expire while Android displays its permission dialog.
      if (_disposed || incoming?.sessionId != request.sessionId) return;

      if (approvedCaps.contains('camera') &&
          rememberCamera &&
          request.trusted) {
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
        deviceId: request.fromId,
        sessionId: request.sessionId,
      );
    } catch (error) {
      _log('Permission request failed while accepting session: $error',
          deviceId: request.fromId, sessionId: request.sessionId);
      _notices.add('Could not verify Android permissions: $error');
    } finally {
      _acceptingSessionId = null;
      if (!_disposed) notifyListeners();
    }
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
        cameraConsents
            .removeWhere((key) => key.startsWith('${message['peer']}:'));
        trustedDevices
            .removeWhere((key, value) => value.peer.id == message['peer']);
        remoteTrustedDevices
            .removeWhere((key, value) => value.peer.id == message['peer']);
        _pendingTrustGrants
            .removeWhere((key, value) => value.peer.id == message['peer']);
        for (final key in _trustGrantTimers.keys.toList()) {
          if (key.startsWith('${message['peer']}:')) {
            _trustGrantTimers.remove(key)?.cancel();
          }
        }
        _pendingTrustRevocations
            .removeWhere((key, value) => value.id == message['peer']);
        unawaited(_persist());

      case 'trust.grant.failed':
        final peerId = message['peerId'];
        final peerPub = message['peerPub'];
        if (peerId is String && peerPub is String) {
          final key = _peerConsentKey(peerId, peerPub);
          final pending = _pendingTrustGrants.remove(key);
          _trustGrantTimers.remove(key)?.cancel();
          if (pending != null) {
            if (!trustedDevices.values.any((device) => device.caps.contains('camera'))) {
              unawaited(Native.setCameraPrepared(false));
            }
            final code = message['code'] as String?;
            final reason = message['reason'] as String?;
            final reasonSuffix =
                (reason != null && reason.isNotEmpty) ? ' ($reason)' : '';
            _log(
              'Unattended access grant rejected: ${_errorText(code)}$reasonSuffix',
              deviceId: peerId,
            );
            _notices.add(
              'Could not enable unattended access: ${_errorText(code)}$reasonSuffix',
            );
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
            isValidCapabilities(caps)) {
          final key = _peerConsentKey(peerId, peerPub);
          final pending = _pendingTrustGrants.remove(key);
          _trustGrantTimers.remove(key)?.cancel();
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
              lastConnectedAt: 0,
            );
            unawaited(_persist());
            if (caps.contains('camera')) unawaited(restoreTrustedCameraStandby());
            _notices.add('Unattended access enabled for ${formatId(peerId)}');
          } else if (pending != null) {
            if (!trustedDevices.values.any((device) => device.caps.contains('camera'))) {
              unawaited(Native.setCameraPrepared(false));
            }
            _log('Unattended access grant acknowledgement did not match the pending request', deviceId: peerId);
          }
        }

      case 'trust.revoked':
        final peerId = message['peerId'];
        final peerPub = message['peerPub'];
        if (peerId is String && peerPub is String) {
          final key = _peerConsentKey(peerId, peerPub);
          trustedDevices.remove(key);
          if (!trustedDevices.values.any((device) => device.caps.contains('camera'))) {
            unawaited(Native.setCameraPrepared(false));
          }
          remoteTrustedDevices.remove(key);
          _pendingTrustRevocations.remove(key);
          _pendingTrustGrants.remove(key);
          _trustGrantTimers.remove(key)?.cancel();
          unawaited(_persist());
          notifyListeners();
        }

      case 'trust.status.changed':
        final peerId = message['peerId'];
        final peerPub = message['peerPub'];
        if (peerId is String &&
            peerPub is String &&
            paired.any((peer) => peer.id == peerId && peer.pub == peerPub)) {
          _requestRemoteTrustStatus(peerId, peerPub);
        }

      case 'trust.status.result':
        final peerId = message['peerId'];
        final peerPub = message['peerPub'];
        final granted = message['granted'];
        final caps = message['caps'];
        if (peerId is String &&
            peerPub is String &&
            granted is bool &&
            isValidDeviceIdentity(peerId, peerPub)) {
          final key = _peerConsentKey(peerId, peerPub);
          Peer? peer;
          for (final item in paired) {
            if (item.id == peerId && item.pub == peerPub) {
              peer = item;
              break;
            }
          }
          final validGrant =
              caps is List && isValidUnattendedCapabilities(caps);

          if (message['direction'] == 'local') {
            // Reconcile our cached "enabled" badge with the authoritative
            // Worker record. A stale local cache must never imply active trust.
            if (granted && peer != null && validGrant) {
              if (!_pendingTrustRevocations.containsKey(key)) {
                final previous = trustedDevices[key];
                trustedDevices[key] = TrustedDevice(
                  peer: peer,
                  name: previous?.name ?? 'Device ${formatId(peerId)}',
                  caps: List<String>.from(caps),
                  createdAt: message['createdAt'] is int
                      ? message['createdAt'] as int
                      : previous?.createdAt ?? 0,
                  lastConnectedAt: message['lastConnectedAt'] is int
                      ? message['lastConnectedAt'] as int
                      : previous?.lastConnectedAt ?? 0,
                );
                unawaited(_persist());
                if (caps.contains('camera')) {
                  unawaited(restoreTrustedCameraStandby());
                }
              }
            } else if (!_pendingTrustGrants.containsKey(key)) {
              trustedDevices.remove(key);
              _pendingTrustRevocations.remove(key);
              if (!trustedDevices.values.any((device) => device.caps.contains('camera'))) {
                unawaited(Native.setCameraPrepared(false));
              }
              unawaited(_persist());
            }
          } else {
            // Backward-compatible default: older Workers only returned the
            // remote owner's grant, without a direction field.
            if (granted && peer != null && validGrant) {
              remoteTrustedDevices[key] = TrustedDevice(
                peer: peer,
                name: 'Trusted by ${formatId(peerId)}',
                caps: List<String>.from(caps),
                createdAt: message['createdAt'] is int
                    ? message['createdAt'] as int
                    : 0,
                lastConnectedAt: message['lastConnectedAt'] is int
                    ? message['lastConnectedAt'] as int
                    : 0,
              );
            } else {
              remoteTrustedDevices.remove(key);
            }
          }
          notifyListeners();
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
        if (host != null || viewer != null || incoming != null ||
            _accepted != null || _acceptingSessionId != null ||
            _outgoingTarget != null) {
          sig?.reject(sessionId);
          _log('Rejected incoming request while device is busy',
              deviceId: id, sessionId: sessionId);
          break;
        }
        final requestedCaps = List<String>.from(caps);
        final pairedPeer = paired.any((p) => p.id == id && p.pub == pub);
        final localGrant = trustedDevices[_peerConsentKey(id, pub)];
        final unattended = message['unattended'] == true &&
            pairedPeer &&
            localGrant != null &&
            isValidUnattendedCapabilities(requestedCaps) &&
            isCapabilitySubset(requestedCaps, localGrant.caps);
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

      case 'session.ended':
        final endedId = message['sessionId'];
        if (incoming?.sessionId == endedId) {
          incoming = null;
          _notices.add('The connection request expired');
        }
        if (host?.sessionId == endedId) {
          unawaited(host!.end('trust_revoked', notifyPeer: false));
        }
        if (viewer?.sessionId == endedId) {
          unawaited(viewer!.end('trust_revoked', notifyPeer: false));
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
                !isCapabilitySubset(granted, saved.caps) ||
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
            onDiagnostic: (detail) => _log(
              detail,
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
          _outgoingTarget = null;
          _outgoingCaps = const [];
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
          _outgoingTarget = null;
          _outgoingCaps = const [];
          _log(
              'Rejected unsolicited or identity-mismatched session acceptance from $id',
              deviceId: id,
              sessionId: sessionId);
          break;
        }
        final caps = List<String>.from(capsRaw);
        _outgoingTarget = null;
        _outgoingCaps = const [];

        final session = ViewerSession(
          sig!,
          identity,
          sessionId,
          peerPub,
          caps,
          (reason) => _viewerEnded(id, caps, reason, sessionId),
        );

        viewer = session;
        session.start(message['turn'] as Json?);

        navKey.currentState?.push(
          MaterialPageRoute(
            builder: (_) => ViewerScreen(
              session: session,
              peerId: id,
            ),
          ),
        );

        _log(
          'Connected to $id as viewer (${caps.join(',')})'
          '${pinnedPub == null ? ' (one-time, not paired)' : ' (trusted device)'}',
        );

      case 'session.rejected':
        _outgoingTarget = null;
        _outgoingCaps = const [];
        final reason = message['reason'] as String?;
        final detail = (reason != null && reason.isNotEmpty)
            ? ' (${_errorText(reason)})'
            : '';
        _log('Outgoing session request rejected$detail');
        _notices.add(
          'The other device declined the connection$detail',
        );

      case 'error':
        _outgoingTarget = null;
        _outgoingCaps = const [];
        // A generic signaling error does not prove that trust.grant failed.
        // Keep the pending grant until its explicit response or timeout.
        _notices.add(_errorText(message['code'] as String?));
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
        'unknown_message' => 'The signaling Worker does not support this request. Deploy the latest RDesk Worker version.',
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
    } else if (reason != 'ended_by_user' && reason != 'capture_stopped') {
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

    navKey.currentState?.maybePop();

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
