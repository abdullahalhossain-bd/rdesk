// Dart port of rdesk-signaling/src/protocol.ts. Formats MUST stay byte-identical.
import 'dart:convert';
import 'dart:isolate';
import 'package:crypto/crypto.dart' as c;
import 'package:cryptography/cryptography.dart';

typedef Json = Map<String, dynamic>;

const capNames = ['view', 'control', 'files', 'camera', 'location', 'audio'];

String b64u(List<int> b) => base64Url.encode(b).replaceAll('=', '');
List<int> unb64u(String s) => base64Url.decode(base64Url.normalize(s));

bool isValidPub(Object? x) {
  if (x is! String || !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(x)) return false;
  try {
    return unb64u(x).length == 32;
  } catch (_) {
    return false;
  }
}

/// 9-digit display ID: first 8 bytes of SHA-256(pub) as uint64, mod 1e9.
String deviceIdFromPub(String pub) {
  final h = c.sha256.convert(unb64u(pub)).bytes;
  var n = BigInt.zero;
  for (final b in h.take(8)) {
    n = (n << 8) | BigInt.from(b);
  }
  return (n % BigInt.from(1000000000)).toString().padLeft(9, '0');
}

/// Validates the binding between a nine-digit device ID and its Ed25519 public key.
bool isValidDeviceIdentity(Object? id, Object? pub) {
  if (id is! String || !RegExp(r'^\d{9}$').hasMatch(id) || !isValidPub(pub))
    return false;
  try {
    return deviceIdFromPub(pub as String) == id;
  } catch (_) {
    return false;
  }
}

/// Validates session capabilities before they reach the UI or RTC layer.
bool isValidCapabilities(Object? value, {bool requireVideo = false}) {
  if (value is! List ||
      value.isEmpty ||
      value.any((cap) => cap is! String || !capNames.contains(cap)))
    return false;
  final caps = value.cast<String>();
  if (caps.toSet().length != caps.length) return false;
  if (requireVideo && !caps.contains('view') && !caps.contains('camera'))
    return false;
  if (!caps.contains('view') &&
      !caps.contains('camera') &&
      !caps.contains('location') &&
      !caps.contains('audio') &&
      !caps.contains('files')) return false;
  if (caps.contains('control') && !caps.contains('view')) return false;
  return true;
}

/// Permissions a host may save for a trusted device. Unlike session
/// capabilities, `control` does not imply `view`: Screen Watch and Screen
/// Control are two independent switches.
/// Keep this and [isAllowedByGrant] aligned with the signaling Worker.
bool isValidGrantCapabilities(Object? value) =>
    value is List &&
    value.isNotEmpty &&
    value.every((cap) => cap is String && capNames.contains(cap)) &&
    value.toSet().length == value.length;

/// Whether a session may start without a new in-app prompt.
/// A control session is `view` + `control` and needs only the control switch.
/// A watch session is `view` without `control` and needs the watch switch.
bool isAllowedByGrant(List<String> requested, List<String> granted) =>
    requested.isNotEmpty &&
    requested.every((cap) =>
        granted.contains(cap) ||
        (cap == 'view' &&
            requested.contains('control') &&
            granted.contains('control')));

/// What the viewer asked to do with the other phone.
enum SessionMode { watch, control, camera, location }

/// Capabilities to request for [mode]. [remoteGrant] is what the other phone
/// saved for us, or null when we have no saved trust there. Extras that were
/// not granted are left out so that a trusted session stays prompt-free.
List<String> sessionCapsFor(
  SessionMode mode, {
  List<String>? remoteGrant,
  bool files = false,
}) {
  bool extra(String cap) => remoteGrant == null || remoteGrant.contains(cap);
  return [
    ...switch (mode) {
      SessionMode.watch => ['view'],
      SessionMode.control => ['view', 'control'],
      SessionMode.camera => ['camera'],
      SessionMode.location => ['location'],
    },
    if (mode != SessionMode.location && extra('audio')) 'audio',
    if (files && extra('files')) 'files',
  ];
}

/// Allows an unpaired one-time session, but never accepts a changed key
/// for a device whose public key has already been pinned by permanent pairing.
bool isPinnedPeerKeyAllowed({
  required String? pinnedPub,
  required String presentedPub,
}) =>
    pinnedPub == null || pinnedPub == presentedPub;

bool isCapabilitySubset(List<String> requested, List<String> allowed) =>
    requested.every(allowed.contains);

String trustGrantMessage(
  String hostId,
  String hostPub,
  String peerId,
  String peerPub,
  List<String> caps,
) {
  final sorted = [...caps]..sort();
  return 'rd-trust-v1|grant|$hostId|$hostPub|$peerId|$peerPub|${sorted.join(',')}';
}

String trustRevokeMessage(
  String hostId,
  String hostPub,
  String peerId,
  String peerPub,
) =>
    'rd-trust-v1|revoke|$hostId|$hostPub|$peerId|$peerPub';

String formatId(String id) => id.length == 9
    ? '${id.substring(0, 3)} ${id.substring(3, 6)} ${id.substring(6)}'
    : id;

String fingerprintOfPub(String pub) => c.sha256.convert(unb64u(pub)).toString();

/// Short Authentication String: both peers compute it locally; a key swap by the server makes them differ.
String sas(String pubA, String pubB) {
  final s = [pubA, pubB]..sort();
  final h = c.sha256.convert(utf8.encode('rd-sas-v1|${s[0]}|${s[1]}')).bytes;
  final n = (h[0] << 24) | (h[1] << 16) | (h[2] << 8) | h[3];
  return (n % 1000000).toString().padLeft(6, '0');
}

String authMessage(String nonce) => 'rd-auth-v1|$nonce';
String sdpMessage(String sessionId, String kind, String fp) =>
    'rd-sdp-v1|$sessionId|$kind|${fp.toUpperCase()}';

final _ed = Ed25519();

class DeviceIdentity {
  DeviceIdentity._(this._kp, this.pub);
  final SimpleKeyPair _kp;
  final String pub;

  static Future<DeviceIdentity> generate() async {
    final kp = await _ed.newKeyPair();
    return DeviceIdentity._(kp, b64u((await kp.extractPublicKey()).bytes));
  }

  static Future<DeviceIdentity> fromSeed(List<int> seed) async {
    final kp = await _ed.newKeyPairFromSeed(seed);
    return DeviceIdentity._(kp, b64u((await kp.extractPublicKey()).bytes));
  }

  Future<List<int>> seed() => _kp.extractPrivateKeyBytes();
  String get deviceId => deviceIdFromPub(pub);

  /// Run CPU-heavy Ed25519 signing away from Flutter's UI isolate.
  ///
  /// The seed is sent to the worker isolate and the same RFC 8032 key is
  /// reconstructed there. This keeps the wire format and public identity
  /// unchanged while preventing signing from blocking the WebSocket timeout.
  Future<String> sign(String message) async {
    final seedBytes = await _kp.extractPrivateKeyBytes();
    final messageBytes = utf8.encode(message);

    final signature = await Isolate.run(() async {
      final algorithm = Ed25519();
      final keyPair = await algorithm.newKeyPairFromSeed(seedBytes);
      return (await algorithm.sign(messageBytes, keyPair: keyPair)).bytes;
    });

    return b64u(signature);
  }
}

Future<bool> verifySig(String pub, String message, Object? sig) async {
  if (!isValidPub(pub) || sig is! String) return false;
  try {
    final bytes = unb64u(sig);
    if (bytes.length != 64) return false;
    final s = Signature(bytes,
        publicKey: SimplePublicKey(unb64u(pub), type: KeyPairType.ed25519));
    return await _ed.verify(utf8.encode(message), signature: s);
  } catch (_) {
    return false;
  }
}

// ---- SDP binding ----
final _fpLine = RegExp(r'^a=fingerprint:sha-256\s+(\S+)',
    multiLine: true, caseSensitive: false);

String? sdpFingerprint(String sdp) =>
    _fpLine.firstMatch(sdp)?.group(1)?.toUpperCase();

bool isValidFingerprint(Object? fp) =>
    fp is String &&
    RegExp(r'^([0-9A-Fa-f]{2}:){31}[0-9A-Fa-f]{2}$').hasMatch(fp);

/// Receiver-side check: valid signature by the expected peer key AND every sha-256
/// fingerprint line in the SDP equals the signed one. Must pass before setRemoteDescription.
Future<bool> verifySignedSdp(
    String peerPub, String sessionId, String kind, Json m) async {
  final sdp = m['sdp'], fp = m['fp'];
  if (sdp is! String || !isValidFingerprint(fp)) return false;
  final lines =
      _fpLine.allMatches(sdp).map((x) => x.group(1)!.toUpperCase()).toList();
  if (lines.isEmpty || lines.any((l) => l != (fp as String).toUpperCase()))
    return false;
  return verifySig(
      peerPub, sdpMessage(sessionId, kind, fp as String), m['sig']);
}
