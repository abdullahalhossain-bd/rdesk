import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../lib/protocol.dart';

const server = 'wss://rdesk-signaling.mda403159.workers.dev/ws';

Future<void> main() async {
  final total = Stopwatch()..start();
  WebSocket? socket;

  try {
    print('RDesk raw WebSocket authentication probe');
    print('1. Generate identity...');
    final identity = await DeviceIdentity.generate().timeout(
      const Duration(seconds: 10),
    );
    print('IDENTITY_OK pubLen=${identity.pub.length} deviceId=${identity.deviceId}');

    print('2. Open raw WebSocket...');
    socket = await WebSocket.connect(server).timeout(
      const Duration(seconds: 15),
    );
    print('WEBSOCKET_OPEN_OK');

    final done = Completer<void>();
    var helloSent = false;
    var challengeSeen = false;
    final timer = Timer(const Duration(seconds: 20), () {
      if (!done.isCompleted) {
        print('TIMEOUT challengeSeen=$challengeSeen helloSent=$helloSent');
        done.complete();
      }
    });

    socket.listen(
      (dynamic raw) async {
        print('SERVER_FRAME type=${raw.runtimeType}');
        try {
          if (raw is! String) {
            print('UNEXPECTED_FRAME_TYPE');
            return;
          }
          final msg = jsonDecode(raw);
          if (msg is! Map<String, dynamic>) {
            print('INVALID_JSON_OBJECT');
            return;
          }

          print('SERVER_MESSAGE type=${msg['t']}');
          if (msg['t'] == 'challenge') {
            if (challengeSeen) {
              print('DUPLICATE_CHALLENGE');
              return;
            }
            challengeSeen = true;
            final nonce = msg['nonce'];
            if (nonce is! String || nonce.isEmpty) {
              print('INVALID_NONCE');
              return;
            }

            print('CHALLENGE_OK nonceLength=${nonce.length}');
            print('SIGN_START');
            final watch = Stopwatch()..start();
            final sig = await identity.sign(authMessage(nonce)).timeout(
              const Duration(seconds: 10),
            );
            print('SIGN_OK ms=${watch.elapsedMilliseconds} sigLen=${sig.length}');

            final localVerify = await verifySig(
              identity.pub,
              authMessage(nonce),
              sig,
            );
            print('LOCAL_VERIFY=${localVerify ? "PASS" : "FAIL"}');

            final hello = jsonEncode({
              't': 'hello',
              'pub': identity.pub,
              'sig': sig,
            });
            print('HELLO_SEND_START bytes=${utf8.encode(hello).length}');
            socket!.add(hello);
            helloSent = true;
            print('HELLO_SENT');
          } else if (msg['t'] == 'ready') {
            print('AUTH_READY deviceId=${msg['deviceId']} expected=${identity.deviceId}');
            if (!done.isCompleted) done.complete();
          } else if (msg['t'] == 'error') {
            print('SERVER_AUTH_ERROR code=${msg['code']}');
            if (!done.isCompleted) done.complete();
          } else {
            print('SERVER_OTHER_MESSAGE keys=${msg.keys.toList()}');
          }
        } catch (e, st) {
          print('CLIENT_HANDLER_EXCEPTION $e');
          print(st);
          if (!done.isCompleted) done.completeError(e);
        }
      },
      onError: (Object e, StackTrace st) {
        print('WEBSOCKET_STREAM_ERROR $e');
        print(st);
        if (!done.isCompleted) done.completeError(e);
      },
      onDone: () {
        print('WEBSOCKET_CLOSED code=${socket?.closeCode} reason=${socket?.closeReason}');
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: false,
    );

    await done.future;
    timer.cancel();
    print('PROBE_FINISHED totalMs=${total.elapsedMilliseconds}');
  } catch (e, st) {
    print('PROBE_FATAL $e');
    print(st);
    rethrow;
  } finally {
    await socket?.close();
  }
}
