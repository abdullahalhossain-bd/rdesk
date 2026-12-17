// Dart port of rdesk-signaling/src/protocol.ts. Formats MUST stay byte-identical.
import 'dart:convert';
import 'package:crypto/crypto.dart' as c;
import 'package:cryptography/cryptography.dart';

typedef Json = Map<String, dynamic>;

const capNames = ['view', 'control', 'files', 'clipboard', 'camera'];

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

String formatId(String id) =>
    id.length == 9 ? '${id.substring(0, 3)} ${id.substring(3, 6)} ${id.substring(6)}' : id;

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

  Future<String> sign(String message) async =>
      b64u((await _ed.sign(utf8.encode(message), keyPair: _kp)).bytes);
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
final _fpLine = RegExp(r'^a=fingerprint:sha-256\s+(\S+)', multiLine: true, caseSensitive: false);

String? sdpFingerprint(String sdp) => _fpLine.firstMatch(sdp)?.group(1)?.toUpperCase();

bool isValidFingerprint(Object? fp) =>
    fp is String && RegExp(r'^([0-9A-Fa-f]{2}:){31}[0-9A-Fa-f]{2}$').hasMatch(fp);

/// Receiver-side check: valid signature by the expected peer key AND every sha-256
/// fingerprint line in the SDP equals the signed one. Must pass before setRemoteDescription.
Future<bool> verifySignedSdp(String peerPub, String sessionId, String kind, Json m) async {
  final sdp = m['sdp'], fp = m['fp'];
  if (sdp is! String || !isValidFingerprint(fp)) return false;
  final lines = _fpLine.allMatches(sdp).map((x) => x.group(1)!.toUpperCase()).toList();
  if (lines.isEmpty || lines.any((l) => l != (fp as String).toUpperCase())) return false;
  return verifySig(peerPub, sdpMessage(sessionId, kind, fp as String), m['sig']);
}
