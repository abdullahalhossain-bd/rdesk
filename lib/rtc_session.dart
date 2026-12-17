import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'file_transfer.dart';
import 'native.dart';
import 'protocol.dart';
import 'signaling.dart';

Map<String, dynamic> rtcConfig(Json? turn) {
  final urls = (turn?['urls'] as List?)?.cast<String>() ?? const <String>[];
  return {
    'sdpSemantics': 'unified-plan',
    'iceServers': [
      if (urls.isNotEmpty)
        {'urls': urls, 'username': turn!['username'], 'credential': turn['credential']},
    ],
  };
}

typedef EndedCb = void Function(String reason);

/// Shared plumbing for host and viewer: peer connection, ICE queue, ordered signaling handling, stats.
abstract class RtcSession {
  RtcSession(this.sig, this.identity, this.sessionId, this.peerPub, this.caps, this.onEnded) {
    // Subscribe synchronously so no signaling message is missed while async setup runs.
    _sub = sig.events.listen((m) {
      _chain = _chain.then((_) => _handle(m)).catchError((Object e) => end('error: $e'));
    });
  }
  final SignalingClient sig;
  final DeviceIdentity identity;
  final String sessionId, peerPub;
  final List<String> caps;
  final EndedCb onEnded;

  RTCPeerConnection? pc;
  RTCDataChannel? ctl;
  FileTransfer? files;
  final quality = ValueNotifier<String>('Connecting...');
  final connected = ValueNotifier<bool>(false);
  StreamSubscription<Json>? _sub;
  Future<void> _chain = Future.value();
  final _pendingIce = <RTCIceCandidate>[];
  bool _remoteSet = false, ended = false;
  Timer? _statsTimer;

  Future<void> makePc(Json? turn) async {
    final p = await createPeerConnection(rtcConfig(turn));
    pc = p;
    p.onIceCandidate = (c) {
      if (c.candidate != null) sig.sendIce(sessionId, c.candidate!, c.sdpMid, c.sdpMLineIndex);
    };
    p.onConnectionState = (s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        connected.value = true;
        quality.value = 'Connected';
        _statsTimer ??= Timer.periodic(const Duration(seconds: 2), (_) => _pollStats());
      } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          s == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        end('connection_lost');
      } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        quality.value = 'Reconnecting...';
      } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnecting ||
          s == RTCPeerConnectionState.RTCPeerConnectionStateNew) {
        quality.value = 'Connecting...';
      }
    };
  }

  Future<void> setRemote(String sdp, String type) async {
    await pc!.setRemoteDescription(RTCSessionDescription(sdp, type));
    _remoteSet = true;
    for (final c in _pendingIce) {
      await pc!.addCandidate(c);
    }
    _pendingIce.clear();
  }

  Future<void> _handle(Json m) async {
    if (ended) return;
    final t = m['t'];
    if (t == 'session.ended' && m['sessionId'] == sessionId) {
      end(m['reason'] as String? ?? 'ended_by_peer', notifyPeer: false);
    } else if (t == 'sig' && m['sessionId'] == sessionId) {
      if (m['kind'] == 'ice') {
        final c = RTCIceCandidate(m['candidate'] as String?, m['sdpMid'] as String?, m['sdpMLineIndex'] as int?);
        if (_remoteSet) {
          await pc!.addCandidate(c);
        } else {
          _pendingIce.add(c);
        }
      } else {
        await onSdp(m['kind'] as String, m);
      }
    }
  }

  Future<void> onSdp(String kind, Json m);

  Future<void> _pollStats() async {
    try {
      final reports = await pc?.getStats() ?? [];
      for (final r in reports) {
        if (r.type == 'candidate-pair' && r.values['state'] == 'succeeded' && r.values['nominated'] == true) {
          final rtt = r.values['currentRoundTripTime'];
          if (rtt is num) {
            final ms = (rtt * 1000).round();
            quality.value = '${ms < 80 ? 'Good' : ms < 200 ? 'Fair' : 'Poor'} - $ms ms';
          }
        }
      }
    } catch (_) {}
  }

  Future<void> end(String reason, {bool notifyPeer = true}) async {
    if (ended) return;
    ended = true;
    if (notifyPeer) sig.endSession(sessionId);
    _statsTimer?.cancel();
    await _sub?.cancel();
    await onClose();
    files?.dispose();
    try { await ctl?.close(); } catch (_) {}
    try { await pc?.close(); } catch (_) {}
    connected.value = false;
    onEnded(reason);
  }

  Future<void> onClose() async {}
}

// ===================== HOST (shares its screen) =====================
class HostSession extends RtcSession {
  HostSession(super.sig, super.identity, super.sessionId, super.peerPub, super.caps, super.onEnded);

  MediaStream? _stream;
  final captureReady = ValueNotifier<bool>(false);
  final _ready = Completer<void>();
  int _msgCount = 0;
  Timer? _rateTimer;

  bool get _controlOn => caps.contains('control');

  Future<void> start(Json? turn) async {
    try {
      await makePc(turn);
      pc!.onDataChannel = (ch) {
        if (ch.label == 'ctl') {
          ctl = ch;
          ch.onMessage = _onCtl;
        } else if (ch.label == 'file') {
          files = FileTransfer(ch, allowed: caps.contains('files'));
        }
      };
      _rateTimer = Timer.periodic(const Duration(seconds: 1), (_) => _msgCount = 0);
      // Camera and screen capture are mutually exclusive session modes.
      // getUserMedia triggers Android's runtime camera permission prompt.
      if (caps.contains('camera')) {
        _stream = await navigator.mediaDevices.getUserMedia({
          'audio': false,
          'video': {
            'facingMode': 'environment',
            'width': {'ideal': 1280},
            'height': {'ideal': 720},
            'frameRate': {'ideal': 24, 'max': 30},
          },
        });
      } else {
        // Request Android consent first, then start the required mediaProjection
        // foreground service before the plugin obtains the MediaProjection token.
        final granted = await Helper.requestCapturePermission();
        if (!granted) throw StateError('Screen capture permission was denied');
        await Native.startProjectionService();
        _stream = await navigator.mediaDevices.getDisplayMedia({'video': true, 'audio': false});
      }
      for (final t in _stream!.getVideoTracks()) {
        t.onEnded = () => end('capture_stopped');
      }
      if (_controlOn) await Native.setControlEnabled(true);
      captureReady.value = true;
      _ready.complete();
    } catch (e, st) {
      debugPrint('RDesk capture startup failed: $e\n$st');
      await end(caps.contains('camera') ? 'camera_permission_denied_or_unavailable' : 'capture_denied');
    }
  }

  @override
  Future<void> onSdp(String kind, Json m) async {
    if (kind != 'offer') return;
    // Never leave the viewer waiting forever if Android capture fails or the host closes during permission flow.
    await _ready.future.timeout(const Duration(seconds: 40));
    if (ended) return;
    if (!await verifySignedSdp(peerPub, sessionId, 'offer', m)) {
      await end('bad_signature');
      return;
    }
    await setRemote(m['sdp'] as String, 'offer');
    for (final t in _stream!.getTracks()) {
      await pc!.addTrack(t, _stream!);
    }
    final answer = await pc!.createAnswer();
    await pc!.setLocalDescription(answer);
    await sig.sendSdp(identity, sessionId, 'answer', answer.sdp!);
  }

  void _onCtl(RTCDataChannelMessage m) {
    if (m.isBinary || ++_msgCount > 120) return; // flood guard
    try {
      final j = jsonDecode(m.text) as Json;
      if (j['k'] == 'cameraSwitch') {
        if (!caps.contains('camera')) return;
        final track = _stream?.getVideoTracks().firstOrNull;
        if (track != null) unawaited(_switchCamera(track));
        return;
      }
      if (!_controlOn) return;
      double n(String k) {
        final v = j[k];
        if (v is! num || v < 0 || v > 1) throw const FormatException('range');
        return v.toDouble();
      }
      switch (j['k']) {
        case 'tap': Native.tap(n('x'), n('y'));
        case 'long': Native.longPress(n('x'), n('y'));
        case 'swipe':
          final ms = (j['ms'] as num).toInt().clamp(50, 3000);
          Native.swipe(n('x1'), n('y1'), n('x2'), n('y2'), ms);
        case 'nav':
          if (const ['back', 'home', 'recents'].contains(j['a'])) Native.nav(j['a'] as String);
        case 'text':
          final s = j['s'];
          if (s is String && s.length <= 1000) Native.text(s);
      }
    } catch (_) {/* malformed input is dropped */}
  }

  Future<void> _switchCamera(MediaStreamTrack track) async {
    try {
      await Helper.switchCamera(track);
    } catch (e) {
      debugPrint('RDesk camera switch failed: $e');
    }
  }

  @override
  Future<void> onClose() async {
    // Release any pending SDP handler waiting for screen/camera capture.
    if (!_ready.isCompleted) _ready.complete();
    _rateTimer?.cancel();
    captureReady.value = false;
    await Native.setControlEnabled(false);
    await Native.stopProjectionService();
    for (final t in _stream?.getTracks() ?? <MediaStreamTrack>[]) {
      await t.stop();
    }
    await _stream?.dispose();
  }
}

// ===================== VIEWER =====================
class ViewerSession extends RtcSession {
  ViewerSession(super.sig, super.identity, super.sessionId, super.peerPub, super.caps, super.onEnded);

  final renderer = RTCVideoRenderer();
  MediaStream? _remoteStream;
  Timer? _connectTimeout;
  Timer? _videoTimeout;
  final hasVideoTrack = ValueNotifier<bool>(false);

  Future<void> start(Json? turn) async {
    try {
      await renderer.initialize();
      await makePc(turn);
      connected.addListener(() {
        if (connected.value) {
          _connectTimeout?.cancel();
          _videoTimeout ??= Timer(const Duration(seconds: 25), () {
            if (!hasVideoTrack.value && !ended) end('video_track_timeout');
          });
        }
      });
      _connectTimeout = Timer(const Duration(seconds: 40), () {
        if (!connected.value && !ended) end('connection_timeout');
      });
      pc!.onTrack = (e) async {
        if (e.track.kind != 'video' || ended) return;
        hasVideoTrack.value = true;
        _videoTimeout?.cancel();
        if (e.streams.isNotEmpty) {
          renderer.srcObject = e.streams.first;
        } else {
          // Unified Plan permits streamless tracks; attach one to a local stream for rendering.
          _remoteStream ??= await createLocalMediaStream('rdesk-remote');
          await _remoteStream!.addTrack(e.track);
          renderer.srcObject = _remoteStream;
        }
      };
      ctl = await pc!.createDataChannel('ctl', RTCDataChannelInit()..ordered = true);
      final f = await pc!.createDataChannel('file', RTCDataChannelInit()..ordered = true);
      files = FileTransfer(f, allowed: caps.contains('files'));
      await pc!.addTransceiver(
          kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
          init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly));
      final offer = await pc!.createOffer();
      await pc!.setLocalDescription(offer);
      await sig.sendSdp(identity, sessionId, 'offer', offer.sdp!);
    } catch (e) {
      await end('setup_failed');
    }
  }

  @override
  Future<void> onSdp(String kind, Json m) async {
    if (kind != 'answer') return;
    if (!await verifySignedSdp(peerPub, sessionId, 'answer', m)) {
      await end('bad_signature');
      return;
    }
    await setRemote(m['sdp'] as String, 'answer');
  }

  bool get canControl => caps.contains('control');
  bool get canSwitchCamera =>
      caps.contains('camera') && ctl?.state == RTCDataChannelState.RTCDataChannelOpen;

  void sendInput(Json msg) {
    if (!canControl || ctl?.state != RTCDataChannelState.RTCDataChannelOpen) return;
    ctl!.send(RTCDataChannelMessage(jsonEncode(msg)));
  }

  void switchRemoteCamera() {
    if (!caps.contains('camera') || ctl?.state != RTCDataChannelState.RTCDataChannelOpen) return;
    ctl!.send(RTCDataChannelMessage(jsonEncode({'k': 'cameraSwitch'})));
  }

  @override
  Future<void> onClose() async {
    _connectTimeout?.cancel();
    _videoTimeout?.cancel();
    hasVideoTrack.value = false;
    renderer.srcObject = null;
    await _remoteStream?.dispose();
    _remoteStream = null;
    await renderer.dispose();
    hasVideoTrack.dispose();
  }
}
