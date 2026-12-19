
import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';
import 'protocol.dart';

/// WebSocket client for the RDesk signaling server.
class SignalingClient {
  SignalingClient(this.identity);

  final DeviceIdentity identity;

  WebSocketChannel? _ch;
  StreamSubscription<dynamic>? _subscription;

  final _events = StreamController<Json>.broadcast();

  Stream<Json> get events => _events.stream;

  String? deviceId;
  Json? turn;

  bool _closed = true;
  bool _connecting = false;

  /// True only after server authentication is completed.
  bool get connected => !_closed && !_connecting;

  Future<void> connect(Uri url) async {
    if (_connecting) {
      throw StateError('WebSocket connection is already in progress');
    }

    await close();

    _connecting = true;
    _closed = true;
    deviceId = null;
    turn = null;

    final ready = Completer<void>();
    late final WebSocketChannel ch;
    var stage = 'WebSocket upgrade';

    void fail(Object error) {
      if (!identical(_ch, ch)) return;

      _closed = true;
      _connecting = false;

      if (!ready.isCompleted) {
        ready.completeError(error);
      }

      _events.add({'t': 'closed'});
    }

    try {
      ch = WebSocketChannel.connect(url);
      _ch = ch;

      await ch.ready.timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw TimeoutException(
          'WebSocket upgrade timed out after 10 seconds',
        ),
      );
      stage = 'waiting for server challenge';

      _subscription = ch.stream.listen(
        (raw) {
          _handleMessage(raw, ch, ready, fail, (next) { stage = next; });
        },
        onDone: () => fail(StateError('WebSocket connection closed')),
        onError: (Object error) => fail(error),
        cancelOnError: true,
      );

      await ready.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => throw TimeoutException(
          'No authenticated server "ready" message within 15 seconds ($stage)',
        ),
      );
    } catch (error) {
      if (!ready.isCompleted) {
        ready.completeError(error);
      }

      _closed = true;
      _connecting = false;

      if (identical(_ch, ch)) {
        _ch = null;
        await _subscription?.cancel();
        _subscription = null;

        try {
          await ch.sink.close();
        } catch (_) {}
      }

      rethrow;
    }
  }

  Future<void> _handleMessage(
    dynamic raw,
    WebSocketChannel ch,
    Completer<void> ready,
    void Function(Object) fail,
    void Function(String) setStage,
  ) async {
    try {
      if (!identical(_ch, ch)) return;

      final String text;

      if (raw is String) {
        text = raw;
      } else if (raw is List<int>) {
        text = utf8.decode(raw);
      } else {
        throw FormatException('Unsupported WebSocket message type');
      }

      final decoded = jsonDecode(text);

      if (decoded is! Map<String, dynamic>) {
        throw FormatException('Invalid server message');
      }

      final m = decoded;

      switch (m['t']) {
        case 'challenge':
          setStage('signing server challenge');
          final nonce = m['nonce'];

          if (nonce is! String || nonce.isEmpty) {
            throw StateError('Invalid server challenge');
          }

          final signature = await identity.sign(authMessage(nonce));

          // During authentication _closed is intentionally true. The active
          // connection is identified by _connecting until the server sends ready.
          if (!identical(_ch, ch) || !_connecting) return;

          ch.sink.add(jsonEncode({
            't': 'hello',
            'pub': identity.pub,
            'sig': signature,
          }));
          setStage('waiting for server authentication response');

          return;

        case 'ready':
          final id = m['deviceId'];

          if (!isValidDeviceIdentity(id, identity.pub) || id != identity.deviceId) {
            throw StateError('Invalid server device ID');
          }

          deviceId = id;
          turn = m['turn'] is Map<String, dynamic>
              ? m['turn'] as Json
              : null;

          _closed = false;
          _connecting = false;

          if (!ready.isCompleted) {
            ready.complete();
          }

          break;

        case 'turn':
          turn = m['turn'] is Map<String, dynamic>
              ? m['turn'] as Json
              : null;
          break;

        case 'error':
          final error = StateError('Server error: ${m['code']}');

          if (!ready.isCompleted) {
            fail(error);
            return;
          }

          break;
      }

      _events.add(m);
    } catch (error) {
      fail(error);
    }
  }

  void send(Json m) {
    if (_closed || _connecting || _ch == null) {
      throw StateError('WebSocket is not authenticated');
    }

    _ch!.sink.add(jsonEncode(m));
  }

  Future<void> close() async {
    _closed = true;
    _connecting = false;

    deviceId = null;
    turn = null;

    final ch = _ch;
    _ch = null;

    final sub = _subscription;
    _subscription = null;

    try {
      await sub?.cancel();
    } catch (_) {}

    try {
      await ch?.sink.close();
    } catch (_) {}
  }

  void requestTrustStatus(String peerId, String peerPub) => send({
    't': 'trust.status',
    'peerId': peerId,
    'peerPub': peerPub,
  });

  void pairOffer() => send({'t': 'pair.offer'});

  void pairClaim(String to, String code) =>
      send({'t': 'pair.claim', 'to': to, 'code': code});

  void pairConfirm(String peer, bool ok) =>
      send({'t': 'pair.confirm', 'peer': peer, 'ok': ok});

  void requestSession(String to, List<String> caps) =>
      send({'t': 'session.request', 'to': to, 'caps': caps});

  void accept(String sid, List<String> caps) =>
      send({'t': 'session.accept', 'sessionId': sid, 'caps': caps});

  void reject(String sid) =>
      send({'t': 'session.reject', 'sessionId': sid});

  void endSession(String sid) =>
      send({'t': 'session.end', 'sessionId': sid});

  void sendIce(String sid, String cand, String? mid, int? idx) {
    send({
      't': 'sig',
      'sessionId': sid,
      'kind': 'ice',
      'candidate': cand,
      'sdpMid': mid,
      'sdpMLineIndex': idx,
    });
  }

  Future<void> sendSdp(
    DeviceIdentity id,
    String sid,
    String kind,
    String sdp,
  ) async {
    final fp = sdpFingerprint(sdp);

    if (fp == null) {
      throw StateError('SDP has no sha-256 fingerprint');
    }

    final signature = await id.sign(sdpMessage(sid, kind, fp));

    send({
      't': 'sig',
      'sessionId': sid,
      'kind': kind,
      'sdp': sdp,
      'fp': fp,
      'sig': signature,
    });
  }
}
