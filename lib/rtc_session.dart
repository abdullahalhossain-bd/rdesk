import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'file_transfer.dart';
import 'native.dart';
import 'live_location.dart';
import 'protocol.dart';
import 'signaling.dart';

Map<String, dynamic> rtcConfig(Json? turn) {
  final rawUrls = turn?['urls'];
  final turnUrls = rawUrls is List
      ? rawUrls.whereType<String>().where((url) => url.isNotEmpty).toList()
      : <String>[];
  final username = turn?['username'];
  final credential = turn?['credential'];
  final iceServers = <Map<String, dynamic>>[
    const {'urls': ['stun:stun.l.google.com:19302']},
    if (turnUrls.isNotEmpty &&
        username is String &&
        username.isNotEmpty &&
        credential is String &&
        credential.isNotEmpty)
      {
        'urls': turnUrls,
        'username': username,
        'credential': credential,
      },
  ];
  return {
    'sdpSemantics': 'unified-plan',
    'iceServers': iceServers,
  };
}

typedef EndedCb = void Function(String reason);

/// Shared plumbing for host and viewer: peer connection, ICE queue, ordered signaling handling, stats.
abstract class RtcSession {
  static const int _maxQueuedMessages = 512;
  static const int _maxPendingIceCandidates = 256;
  RtcSession(this.sig, this.identity, this.sessionId, this.peerPub, this.caps,
      this.onEnded) {
    // Subscribe synchronously so no signaling message is missed while async setup runs.
    _sub = sig.events.listen((m) {
      if (_queuedMessages >= _maxQueuedMessages) {
        unawaited(end('signaling_queue_overflow'));
        return;
      }
      _queuedMessages++;
      _chain = _chain
          .then((_) => _handle(m))
          .whenComplete(() {
            _queuedMessages--;
          })
          .catchError((Object e) => end('error: $e'));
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
  int _queuedMessages = 0;
  final _pendingIce = <RTCIceCandidate>[];
  bool _remoteSet = false, ended = false;
  Timer? _statsTimer;
  MediaStream? _voiceCapture;
  RTCRtpSender? _voiceSender;
  MediaStreamTrack? _remoteAudioTrack;
  final voiceEnabled = ValueNotifier<bool>(false);

  Future<void> makePc(Json? turn) async {
    final p = await createPeerConnection(rtcConfig(turn));
    pc = p;
    p.onTrack = (event) {
      if (event.track.kind == 'audio') {
        _remoteAudioTrack = event.track;
        event.track.enabled = true;
      }
    };
    p.onIceCandidate = (c) {
      if (c.candidate != null)
        sig.sendIce(sessionId, c.candidate!, c.sdpMid, c.sdpMLineIndex);
    };
    p.onConnectionState = (s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        connected.value = true;
        quality.value = 'Connected';
        _statsTimer ??=
            Timer.periodic(const Duration(seconds: 2), (_) => _pollStats());
      } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          s == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        end('connection_lost');
      } else if (s ==
          RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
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
        final c = RTCIceCandidate(m['candidate'] as String?,
            m['sdpMid'] as String?, m['sdpMLineIndex'] as int?);
        if (_remoteSet) {
          await pc!.addCandidate(c);
        } else {
          if (_pendingIce.length >= _maxPendingIceCandidates) {
            unawaited(end('ice_candidate_overflow'));
            return;
          }
          _pendingIce.add(c);
        }
      } else {
        await onSdp(m['kind'] as String, m);
      }
    }
  }

  Future<void> onSdp(String kind, Json m);

  Future<void> setVoiceEnabled(bool enabled) async {
    if (!caps.contains('audio'))
      throw StateError('This session does not include voice communication');
    if (ended || enabled == voiceEnabled.value) return;
    if (enabled && (pc == null || !connected.value || _voiceSender == null)) {
      throw StateError(
          'Wait until the secure two-way audio connection is ready');
    }
    if (!enabled) {
      await _stopVoice();
      return;
    }
    if (!await Native.trustedPermissionsGranted(const ['audio'])) {
      throw StateError(
          'Microphone permission is no longer granted. Re-enable it in Android Settings; RDesk will not ask again during a session.');
    }
    final capture = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true
      },
      'video': false,
    });
    if (ended) {
      for (final track in capture.getTracks()) {
        try {
          await track.stop();
        } catch (_) {}
      }
      await capture.dispose();
      return;
    }
    final track = capture.getAudioTracks().firstOrNull;
    if (track == null) {
      await capture.dispose();
      throw StateError('No microphone audio track was created');
    }
    try {
      final sender = _voiceSender;
      if (sender == null)
        throw StateError(
            'This session did not negotiate a two-way audio channel');
      await sender.replaceTrack(track);
      await Native.setMicrophoneSharing(true);
      _voiceCapture = capture;
      _remoteAudioTrack?.enabled = true;
      voiceEnabled.value = true;
    } catch (_) {
      try {
        await _voiceSender?.replaceTrack(null);
      } catch (_) {}
      for (final item in capture.getTracks()) {
        try {
          await item.stop();
        } catch (_) {}
      }
      await capture.dispose();
      rethrow;
    }
  }

  Future<void> _stopVoice() async {
    voiceEnabled.value = false;
    // Muting the local microphone must not mute incoming peer audio.
    try {
      await _voiceSender?.replaceTrack(null);
    } catch (_) {}
    final capture = _voiceCapture;
    _voiceCapture = null;
    for (final track in capture?.getTracks() ?? <MediaStreamTrack>[]) {
      try {
        await track.stop();
      } catch (_) {}
    }
    try {
      await capture?.dispose();
    } catch (_) {}
    try {
      await Native.setMicrophoneSharing(false);
    } catch (_) {}
  }

  Future<void> _pollStats() async {
    try {
      final reports = await pc?.getStats() ?? [];
      for (final r in reports) {
        if (r.type == 'candidate-pair' &&
            r.values['state'] == 'succeeded' &&
            r.values['nominated'] == true) {
          final rtt = r.values['currentRoundTripTime'];
          if (rtt is num) {
            final ms = (rtt * 1000).round();
            quality.value =
                '${ms < 80 ? 'Good' : ms < 200 ? 'Fair' : 'Poor'} - $ms ms';
          }
        }
      }
    } catch (_) {}
  }

  Future<void> end(String reason, {bool notifyPeer = true}) async {
    if (ended) return;
    ended = true;

    // A lost signaling socket must never prevent local media/resource cleanup.
    if (notifyPeer && sig.connected) {
      try {
        sig.endSession(sessionId);
      } catch (_) {
        // The peer will observe the transport closing; continue local cleanup.
      }
    }

    _statsTimer?.cancel();
    await _stopVoice();
    voiceEnabled.dispose();
    try {
      await _sub?.cancel();
    } catch (_) {}
    try {
      await onClose();
    } catch (_) {}
    try {
      files?.dispose();
    } catch (_) {}
    try {
      await ctl?.close();
    } catch (_) {}
    try {
      await pc?.close();
    } catch (_) {}
    connected.value = false;
    onEnded(reason);
  }

  Future<void> onClose() async {}
}

// ===================== HOST (shares its screen) =====================
class HostSession extends RtcSession {
  HostSession(super.sig, super.identity, super.sessionId, super.peerPub,
      super.caps, super.onEnded, {this.onDiagnostic});

  final void Function(String message)? onDiagnostic;

  MediaStream? _screenCapture, _cameraCapture, _screenStream, _cameraStream;
  final captureReady = ValueNotifier<bool>(false);
  final screenReady = ValueNotifier<bool>(false);
  final cameraReady = ValueNotifier<bool>(false);
  final _ready = Completer<void>();
  final locationSharing = ValueNotifier<bool>(false);
  StreamSubscription<Map<String, dynamic>>? _locationSub;
  int _msgCount = 0;
  Timer? _rateTimer;

  bool get _controlOn => caps.contains('control');

  Future<void> startLocationSharing() async {
    if (ended || !caps.contains('location'))
      throw StateError('This session does not include live location access');
    if (ctl?.state != RTCDataChannelState.RTCDataChannelOpen)
      throw StateError('Wait until the secure data channel is ready');
    if (locationSharing.value) return;
    _locationSub = Native.locationUpdates.listen((data) {
      final fix = LiveLocation.fromJson(data);
      if (fix == null ||
          ended ||
          ctl?.state != RTCDataChannelState.RTCDataChannelOpen) return;
      ctl!.send(RTCDataChannelMessage(jsonEncode(fix.toMessage())));
    });
    try {
      if (!await Native.trustedPermissionsGranted(const ['location'])) {
        throw StateError(
            'Location permission is no longer granted. Re-enable it in Android Settings; RDesk will not ask again during a session.');
      }
      await Native.startLocationSharing();
      if (ended) {
        await stopLocationSharing();
        return;
      }
      locationSharing.value = true;
    } catch (_) {
      await _locationSub?.cancel();
      _locationSub = null;
      await Native.stopLocationSharing();
      rethrow;
    }
  }

  Future<void> stopLocationSharing() async {
    final wasSharing = locationSharing.value;
    locationSharing.value = false;
    await _locationSub?.cancel();
    _locationSub = null;
    if (wasSharing &&
        !ended &&
        ctl?.state == RTCDataChannelState.RTCDataChannelOpen) {
      ctl!.send(RTCDataChannelMessage(jsonEncode({'k': 'locationStopped'})));
    }
    await Native.stopLocationSharing();
  }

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
      _rateTimer =
          Timer.periodic(const Duration(seconds: 1), (_) => _msgCount = 0);
      // Every requested video source must start; partial dual-source sessions are not reported as ready.
      if (caps.contains('view')) {
        final granted = await Helper.requestCapturePermission();
        if (ended) return;
        if (!granted) throw StateError('Screen capture permission was denied');
        await Native.startProjectionService();
        if (ended) return;
        final capture = await navigator.mediaDevices
            .getDisplayMedia({'video': true, 'audio': false});
        if (ended) {
          for (final track in capture.getTracks()) {
            try {
              await track.stop();
            } catch (_) {}
          }
          await capture.dispose();
          return;
        }
        _screenCapture = capture;
        _screenStream = await createLocalMediaStream('rdesk-screen');
        if (ended) {
          await _screenStream?.dispose();
          _screenStream = null;
          await _screenCapture?.dispose();
          _screenCapture = null;
          return;
        }
        for (final track in _screenCapture!.getVideoTracks()) {
          await _screenStream!.addTrack(track);
          track.onEnded = () => end('capture_stopped');
        }
        screenReady.value = _screenStream!.getVideoTracks().isNotEmpty;
      }
      if (caps.contains('camera')) {
        try {
          if (!await Native.trustedPermissionsGranted(const ['camera'])) {
            throw StateError(
                'Camera permission is no longer granted. Re-enable it in Android Settings; RDesk will not ask again during a session.');
          }
          // Android 14+ requires camera use from a declared camera foreground
          // service type when the capture continues while the app is backgrounded.
          await Native.setCameraSharing(true);
          final cameraCapture = await navigator.mediaDevices.getUserMedia({
            'audio': false,
            'video': {
              'facingMode': 'environment',
              'width': {'ideal': 1280},
              'height': {'ideal': 720},
              'frameRate': {'ideal': 24, 'max': 30},
            },
          });
          if (ended) {
            for (final track in cameraCapture.getTracks()) {
              try {
                await track.stop();
              } catch (_) {}
            }
            await cameraCapture.dispose();
            await Native.setCameraSharing(false);
            return;
          }
          _cameraCapture = cameraCapture;
          _cameraStream = await createLocalMediaStream('rdesk-camera');
          if (ended) {
            await _cameraStream?.dispose();
            _cameraStream = null;
            await _cameraCapture?.dispose();
            _cameraCapture = null;
            await Native.setCameraSharing(false);
            return;
          }
          for (final track in _cameraCapture!.getVideoTracks()) {
            await _cameraStream!.addTrack(track);
            track.onEnded = () {
              cameraReady.value = false;
              unawaited(Native.setCameraSharing(false));
              onDiagnostic?.call('Camera video track failed unexpectedly');
            };
          }
          cameraReady.value = _cameraStream!.getVideoTracks().isNotEmpty;
          if (!cameraReady.value) {
            throw StateError('Camera did not provide a video track');
          }
        } catch (e, st) {
          debugPrint('RDesk camera startup failed: $e\\n$st');
          for (final track in _cameraStream?.getTracks() ??
              _cameraCapture?.getTracks() ??
              <MediaStreamTrack>[]) {
            try {
              await track.stop();
            } catch (_) {}
          }
          try {
            await _cameraStream?.dispose();
          } catch (_) {}
          try {
            await _cameraCapture?.dispose();
          } catch (_) {}
          _cameraStream = null;
          _cameraCapture = null;
          try {
            await Native.setCameraSharing(false);
          } catch (_) {}
          cameraReady.value = false;
          final trace = st.toString();
          onDiagnostic?.call(
            'Camera capture startup failed: $e\\n${trace.length > 3000 ? trace.substring(0, 3000) : trace}',
          );
          // Camera is optional when another approved capability (such as screen)
          // is already available. Do not tear down a working screen session.
        }
      }
      if (!screenReady.value &&
          !cameraReady.value &&
          !caps.contains('location') &&
          !caps.contains('audio') &&
          !caps.contains('files')) {
        throw StateError('No requested session capability could be started');
      }
      if (_controlOn) {
        if (!await Native.accessibilityEnabled())
          throw StateError(
              'Remote control requires RDesk Accessibility to be enabled');
        if (ended) return;
        await Native.setControlEnabled(true);
        if (ended) {
          await Native.setControlEnabled(false);
          return;
        }
      }
      if (ended) return;
      captureReady.value = true;
      if (!_ready.isCompleted) _ready.complete();
    } catch (e, st) {
      debugPrint('RDesk capture startup failed: $e\\n$st');
      if (!_ready.isCompleted) _ready.complete();
      final failureReason = !screenReady.value && caps.contains('view')
          ? 'screen_capture_denied_or_unavailable'
          : !cameraReady.value && caps.contains('camera')
              ? 'camera_capture_denied_or_unavailable'
              : 'session_start_failed';
      await end(failureReason);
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
    if (caps.contains('audio')) {
      final audioTransceiver = (await pc!.getTransceivers())
          .where((transceiver) => transceiver.receiver.track?.kind == 'audio')
          .firstOrNull;
      _voiceSender = audioTransceiver?.sender;
    }
    if (_screenStream != null) {
      for (final track in _screenStream!.getVideoTracks()) {
        await pc!.addTrack(track, _screenStream!);
      }
    }
    if (_cameraStream != null) {
      for (final track in _cameraStream!.getVideoTracks()) {
        await pc!.addTrack(track, _cameraStream!);
      }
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
        final track = _cameraStream?.getVideoTracks().firstOrNull;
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
        case 'tap':
          Native.tap(n('x'), n('y'));
        case 'long':
          Native.longPress(n('x'), n('y'));
        case 'swipe':
          final ms = (j['ms'] as num).toInt().clamp(50, 3000);
          Native.swipe(n('x1'), n('y1'), n('x2'), n('y2'), ms);
        case 'nav':
          if (const ['back', 'home', 'recents'].contains(j['a']))
            Native.nav(j['a'] as String);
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

  Future<void> stopCamera() async {
    if (ctl?.state == RTCDataChannelState.RTCDataChannelOpen) {
      ctl!.send(RTCDataChannelMessage(jsonEncode({'k': 'cameraStopped'})));
    }
    cameraReady.value = false;
    for (final track in _cameraStream?.getTracks() ?? <MediaStreamTrack>[]) {
      try {
        await track.stop();
      } catch (_) {}
    }
    try {
      await _cameraStream?.dispose();
    } catch (_) {}
    try {
      await _cameraCapture?.dispose();
    } catch (_) {}
    _cameraStream = null;
    _cameraCapture = null;
    await Native.setCameraSharing(false);
    captureReady.value = screenReady.value;
  }

  @override
  Future<void> onClose() async {
    if (!_ready.isCompleted) _ready.complete();
    try {
      await stopLocationSharing();
    } finally {
      locationSharing.dispose();
    }
    _rateTimer?.cancel();
    captureReady.value = false;
    screenReady.value = false;
    cameraReady.value = false;
    try {
      await Native.setControlEnabled(false);
    } catch (_) {
      // Continue stopping projection and disposing media even if accessibility
      // control has already become unavailable.
    }
    try {
      await Native.setCameraSharing(false);
    } catch (_) {}
    try {
      await Native.stopProjectionService();
    } catch (_) {
      // The Android service may already have stopped with the app/activity.
    }
    for (final stream in [
      _screenStream,
      _cameraStream,
      _screenCapture,
      _cameraCapture
    ]) {
      for (final track in stream?.getTracks() ?? <MediaStreamTrack>[]) {
        try {
          await track.stop();
        } catch (_) {}
      }
      try {
        await stream?.dispose();
      } catch (_) {}
    }
    _screenStream = null;
    _cameraStream = null;
    _screenCapture = null;
    _cameraCapture = null;
    captureReady.dispose();
    screenReady.dispose();
    cameraReady.dispose();
  }
}

// ===================== VIEWER =====================
class ViewerSession extends RtcSession {
  ViewerSession(super.sig, super.identity, super.sessionId, super.peerPub,
      super.caps, super.onEnded);

  final renderer = RTCVideoRenderer();
  final cameraRenderer = RTCVideoRenderer();
  MediaStream? _remoteStream;
  Timer? _connectTimeout;
  Timer? _videoTimeout;
  int _receivedVideoTrackCount = 0;
  final hasVideoTrack = ValueNotifier<bool>(false);
  final hasScreenTrack = ValueNotifier<bool>(false);
  final hasCameraTrack = ValueNotifier<bool>(false);
  final remoteLocation = ValueNotifier<LiveLocation?>(null);

  bool get _hasAllExpectedVideoTracks {
    final expectsScreen = caps.contains('view');
    final expectsCamera = caps.contains('camera');
    if (!expectsScreen && !expectsCamera) return true;
    // Camera and screen are independent optional video sources. A failed camera
    // must not terminate a healthy screen session (and vice versa).
    return (expectsScreen && hasScreenTrack.value) ||
        (expectsCamera && hasCameraTrack.value);
  }

  Future<void> start(Json? turn) async {
    try {
      await renderer.initialize();
      await cameraRenderer.initialize();
      await makePc(turn);
      connected.addListener(() {
        if (connected.value) {
          _connectTimeout?.cancel();
          if ((caps.contains('view') || caps.contains('camera')) &&
              !_hasAllExpectedVideoTracks) {
            _videoTimeout ??= Timer(const Duration(seconds: 25), () {
              final hasNonVideoCapability =
                  caps.any((cap) => const ['files', 'audio', 'location'].contains(cap));
              if (!_hasAllExpectedVideoTracks &&
                  !hasNonVideoCapability &&
                  !ended) {
                end('video_track_timeout');
              }
            });
          }
        }
      });
      _connectTimeout = Timer(const Duration(seconds: 40), () {
        if (!connected.value && !ended) end('connection_timeout');
      });
      pc!.onTrack = (e) async {
        if (ended) return;
        if (e.track.kind == 'audio') {
          _remoteAudioTrack = e.track;
          e.track.enabled = true;
          return;
        }
        if (e.track.kind != 'video') return;
        final stream = e.streams.isNotEmpty ? e.streams.first : null;
        // Android WebRTC may omit or rewrite the MediaStream id on a
        // camera-only session. In that case route the sole video track to the
        // camera renderer instead of leaving the camera stage waiting forever.
        final streamId = stream?.id ?? '';
        final isCamera = streamId == 'rdesk-camera'
            ? true
            : streamId == 'rdesk-screen'
                ? false
                : (!caps.contains('view') && caps.contains('camera')) ||
                    (caps.contains('view') && caps.contains('camera') &&
                        _receivedVideoTrackCount > 0);
        _receivedVideoTrackCount++;
        final target = isCamera ? cameraRenderer : renderer;
        if (stream != null) {
          target.srcObject = stream;
        } else {
          _remoteStream ??= await createLocalMediaStream('rdesk-remote');
          await _remoteStream!.addTrack(e.track);
          target.srcObject = _remoteStream;
        }
        if (isCamera) {
          hasCameraTrack.value = true;
          e.track.onEnded = () {
            hasCameraTrack.value = false;
            hasVideoTrack.value = hasScreenTrack.value;
          };
        } else {
          hasScreenTrack.value = true;
          e.track.onEnded = () {
            hasScreenTrack.value = false;
            hasVideoTrack.value = hasCameraTrack.value;
          };
        }
        hasVideoTrack.value = hasScreenTrack.value || hasCameraTrack.value;
        if (_hasAllExpectedVideoTracks) _videoTimeout?.cancel();
      };
      ctl = await pc!
          .createDataChannel('ctl', RTCDataChannelInit()..ordered = true);
      ctl!.onMessage = (message) {
        if (message.isBinary || ended) return;
        try {
          final data = jsonDecode(message.text) as Json;
          if (data['k'] == 'location') {
            remoteLocation.value = LiveLocation.fromJson(data);
          } else if (data['k'] == 'locationStopped') {
            remoteLocation.value = null;
          } else if (data['k'] == 'cameraStopped') {
            hasCameraTrack.value = false;
            hasVideoTrack.value = hasScreenTrack.value;
            cameraRenderer.srcObject = null;
          }
        } catch (_) {}
      };
      final f = await pc!
          .createDataChannel('file', RTCDataChannelInit()..ordered = true);
      files = FileTransfer(f, allowed: caps.contains('files'));
      if (caps.contains('audio')) {
        final audioTransceiver = await pc!.addTransceiver(
          kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
          init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
        );
        _voiceSender = audioTransceiver.sender;
      }
      final slots =
          (caps.contains('view') ? 1 : 0) + (caps.contains('camera') ? 1 : 0);
      for (var i = 0; i < slots; i++) {
        await pc!.addTransceiver(
            kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
            init: RTCRtpTransceiverInit(
                direction: TransceiverDirection.RecvOnly));
      }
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

  void sendInput(Json msg) {
    if (!canControl || ctl?.state != RTCDataChannelState.RTCDataChannelOpen)
      return;
    ctl!.send(RTCDataChannelMessage(jsonEncode(msg)));
  }

  void switchRemoteCamera() {
    if (!caps.contains('camera') ||
        ctl?.state != RTCDataChannelState.RTCDataChannelOpen) return;
    ctl!.send(RTCDataChannelMessage(jsonEncode({'k': 'cameraSwitch'})));
  }

  @override
  Future<void> onClose() async {
    _connectTimeout?.cancel();
    _videoTimeout?.cancel();
    hasVideoTrack.value = false;
    hasScreenTrack.value = false;
    hasCameraTrack.value = false;
    renderer.srcObject = null;
    cameraRenderer.srcObject = null;
    await _remoteStream?.dispose();
    _remoteStream = null;
    await renderer.dispose();
    await cameraRenderer.dispose();
    hasVideoTrack.dispose();
    hasScreenTrack.dispose();
    hasCameraTrack.dispose();
    remoteLocation.dispose();
  }
}
