import 'dart:async';

import '../lib/protocol.dart';
import '../lib/signaling.dart';

/// Desktop/PC diagnostic: exercises the same Dart Ed25519 and signaling
/// authentication code used by the Flutter app, without an Android device.
Future<void> main() async {
  const server = 'wss://rdesk-signaling.mda403159.workers.dev/ws';
  final total = Stopwatch()..start();

  try {
    stdout('RDesk PC authentication diagnostic');
    stdout('1/4 Generating Ed25519 identity...');
    final keyWatch = Stopwatch()..start();
    final identity = await DeviceIdentity.generate().timeout(
      const Duration(seconds: 10),
    );
    stdout('   OK in ${keyWatch.elapsedMilliseconds} ms');
    stdout('   Public key length: ${identity.pub.length}');
    stdout('   Device ID: ${identity.deviceId}');

    stdout('2/4 Signing challenge locally...');
    const nonce = 'rdesk-pc-diagnostic-nonce';
    final signWatch = Stopwatch()..start();
    final signature = await identity.sign(authMessage(nonce)).timeout(
      const Duration(seconds: 10),
    );
    stdout('   OK in ${signWatch.elapsedMilliseconds} ms');
    stdout('   Signature length: ${signature.length}');

    stdout('3/4 Verifying signature locally...');
    final valid = await verifySig(
      identity.pub,
      authMessage(nonce),
      signature,
    ).timeout(const Duration(seconds: 10));
    if (!valid) {
      throw StateError('Local Ed25519 signature verification FAILED');
    }
    stdout('   OK: signature verified');

    stdout('4/4 Authenticating against Cloudflare Worker...');
    final client = SignalingClient(identity);
    try {
      await client.connect(Uri.parse(server)).timeout(
        const Duration(seconds: 25),
      );
      stdout('   OK: server authenticated this Dart client');
      stdout('   Server device ID: ${client.deviceId}');
      stdout('   Device ID matches: ${client.deviceId == identity.deviceId}');
      if (client.deviceId != identity.deviceId) {
        throw StateError('Server device ID does not match local identity');
      }
    } finally {
      await client.close();
    }

    stdout('PASS: all PC authentication checks completed.');
    stdout('Total: ${total.elapsedMilliseconds} ms');
  } catch (error, stack) {
    stderr('FAIL: $error');
    stderr(stack.toString());
    rethrow;
  }
}

void stdout(String message) => print(message);
void stderr(String message) => print(message);
