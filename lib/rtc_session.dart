import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
    const {
      'urls': ['stun:stun.l.google.com:19302']
    },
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
      _chain = _chain.then((_) => _handle(m)).whenComplete(() {
        _queuedMessages--;
      }).catchError((Object e) => end('error: $e'));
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
        unawaited(Helper.setSpeakerphoneOn(true).catchError((_) {}));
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

  bool _voiceBusy = false;

  /// Ignores taps while a previous switch is still in progress, so a double tap
  /// cannot open two captures.
  Future<void> setVoiceEnabled(bool enabled) async {
    if (_voiceBusy) return;
    _voiceBusy = true;
    try {
      await _setVoice(enabled);
    } finally {
      _voiceBusy = false;
    }
  }

  Future<void> _setVoice(bool enabled) async {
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
      track.enabled = true;
      await sender.replaceTrack(track);
      try {
        await Helper.setMicrophoneMute(false, track);
      } catch (_) {}
      try {
        await Helper.setSpeakerphoneOn(true);
      } catch (_) {}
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
  // Keeps a user-approved MediaProjection track alive inside the foreground
  // service across back-to-back sessions so the user only taps "Start now"
  // once while casting remains active. Call releaseSharedScreenCapture() to
  // explicitly stop the foreground service and release the OS capture token.
  static MediaStream? _sharedScreenCapture;
  static MediaStreamTrack? _sharedScreenTrack;
  static bool _sharedServiceRunning = false;

  static Future<void> releaseSharedScreenCapture() async {
    final track = _sharedScreenTrack;
    final capture = _sharedScreenCapture;
    _sharedScreenTrack = null;
    _sharedScreenCapture = null;
    _sharedServiceRunning = false;
    try {
      await track?.stop();
    } catch (_) {}
    try {
      await capture?.dispose();
    } catch (_) {}
    try {
      await Native.stopProjectionService();
    } catch (_) {}
  }

  HostSession(super.sig, super.identity, super.sessionId, super.peerPub,
      super.caps, super.onEnded,
      {this.onDiagnostic});

  final void Function(String message)? onDiagnostic;

  MediaStream? _screenCapture, _cameraCapture, _screenStream, _cameraStream;
  final Set<String> _screenTrackIds = {};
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
          void shareWhenOpen(RTCDataChannelState? state) {
            if (state == RTCDataChannelState.RTCDataChannelOpen &&
                caps.contains('location') &&
                !locationSharing.value) {
              unawaited(startLocationSharing().catchError((error) {
                debugPrint('RDesk live location startup failed: $error');
              }));
            }
          }

          ch.onDataChannelState = shareWhenOpen;
          shareWhenOpen(ch.state);
        } else if (ch.label == 'file') {
          files = FileTransfer(ch, allowed: caps.contains('files'));
        }
      };
      _rateTimer =
          Timer.periodic(const Duration(seconds: 1), (_) => _msgCount = 0);
      // Independent captures: camera failure does not interrupt screen control.
      if (caps.contains('view')) {
        if (_sharedScreenCapture != null && _sharedScreenTrack != null) {
          _screenCapture = _sharedScreenCapture;
          _sharedScreenTrack!.enabled = true;
          _sharedScreenTrack!.onEnded = () {
            unawaited(HostSession.releaseSharedScreenCapture());
            if (!ended) end('capture_stopped');
          };
          if (!_sharedServiceRunning) {
            await Native.startProjectionService();
            _sharedServiceRunning = true;
          }
        } else {
          final granted = await Helper.requestCapturePermission();
          if (ended) return;
          if (!granted)
            throw StateError('Screen capture permission was denied');
          await Native.startProjectionService();
          _sharedServiceRunning = true;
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
            await HostSession.releaseSharedScreenCapture();
            return;
          }
          _sharedScreenCapture = capture;
          final videoTracks = capture.getVideoTracks();
          _sharedScreenTrack =
              videoTracks.isNotEmpty ? videoTracks.first : null;
          _screenCapture = capture;
        }
        _screenStream = await createLocalMediaStream('rdesk-screen');
        if (ended) {
          await _screenStream?.dispose();
          _screenStream = null;
          if (_sharedScreenTrack != null) {
            _sharedScreenTrack!.enabled = false;
          }
          _screenCapture = null;
          return;
        }
        for (final track in _screenCapture!.getVideoTracks()) {
          await _screenStream!.addTrack(track);
          track.onEnded = () {
            unawaited(HostSession.releaseSharedScreenCapture());
            if (!ended) end('capture_stopped');
          };
        }
        screenReady.value = _screenStream!.getVideoTracks().isNotEmpty;
      }
      if (caps.contains('camera')) {
        try {
          if (!await Native.trustedPermissionsGranted(const ['camera'])) {
            throw StateError(
                'Camera permission is no longer granted. Re-enable it in Android Settings; RDesk will not ask again during a session.');
          }
          // Arm the camera foreground service while Android permits while-in-use access.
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
          try {
            await Native.setCameraSharing(false);
          } catch (_) {}
          cameraReady.value = false;
          final trace = st.toString();
          onDiagnostic?.call(
            'Camera capture startup failed: $e\n${trace.length > 3000 ? trace.substring(0, 3000) : trace}',
          );
          // Camera is an optional source when another approved capability
          // (screen, location, voice, or files) can keep the session useful.
        }
      }
      if (!screenReady.value &&
          !cameraReady.value &&
          !caps.contains('location') &&
          !caps.contains('audio') &&
          !caps.contains('files')) {
        throw StateError('No requested video source could be started');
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
      await end(caps.contains('view')
          ? 'capture_denied'
          : 'camera_permission_denied_or_unavailable');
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
      final transceivers = await pc!.getTransceivers();
      final audioTransceiver = transceivers
          .where((transceiver) =>
              transceiver.receiver.track?.kind == 'audio' ||
              transceiver.sender.track?.kind == 'audio')
          .firstOrNull;
      // The offer creates a receive-only transceiver here by default; without
      // this the host microphone can never be heard by the viewer.
      await audioTransceiver?.setDirection(TransceiverDirection.SendRecv);
      _voiceSender = audioTransceiver?.sender;
    }
    if (_screenStream != null) {
      for (final track in _screenStream!.getVideoTracks()) {
        final sender = await pc!.addTrack(track, _screenStream!);
        final trackId = track.id;
        if (trackId != null) _screenTrackIds.add(trackId);
        await _configureInitialScreenSender(sender);
      }
    }
    if (_cameraStream != null) {
      for (final track in _cameraStream!.getVideoTracks()) {
        await pc!.addTrack(track, _cameraStream!);
      }
    }
    await _preferVp8ForScreenTransceivers();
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
      if (j['k'] == 'quality') {
        final mode = j['mode'];
        if (mode is String &&
            const ['low', 'balanced', 'high'].contains(mode)) {
          unawaited(_applyVideoQuality(mode));
        }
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
        case 'clipboard':
          final text = j['text'];
          if (text is String && text.isNotEmpty && text.length <= 65536) {
            unawaited(Clipboard.setData(ClipboardData(text: text)));
          }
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

  Future<void> _configureInitialScreenSender(RTCRtpSender sender) async {
    try {
      final params = sender.parameters;
      params.degradationPreference =
          RTCDegradationPreference.MAINTAIN_RESOLUTION;
      for (final encoding in params.encodings ?? const <RTCRtpEncoding>[]) {
        encoding.maxBitrate = 1500000;
        encoding.maxFramerate = 24;
      }
      await sender.setParameters(params);
    } catch (_) {
      // Encoding parameter support varies by platform/device.
    }
  }

  Future<void> _preferVp8ForScreenTransceivers() async {
    try {
      final capabilities = await getRtpSenderCapabilities('video');
      final vp8 = (capabilities.codecs ?? const <RTCRtpCodecCapability>[])
          .where((codec) => codec.mimeType.toLowerCase().contains('vp8'))
          .toList();
      if (vp8.isEmpty) return;
      final rest = (capabilities.codecs ?? const <RTCRtpCodecCapability>[])
          .where((codec) => !codec.mimeType.toLowerCase().contains('vp8'))
          .toList();
      for (final transceiver in await pc!.getTransceivers()) {
        final track = transceiver.sender.track;
        if (track != null && _screenTrackIds.contains(track.id)) {
          await transceiver.setCodecPreferences([...vp8, ...rest]);
        }
      }
    } catch (_) {
      // Codec preference APIs are not supported by every flutter_webrtc target.
    }
  }

  /// Dynamically adjusts WebRTC video encoding parameters without dropping the session.
  Future<void> _applyVideoQuality(String mode) async {
    final peer = pc;
    if (peer == null || ended) return;
    final (int maxBitrate, int maxFps, double scaleDown) = switch (mode) {
      'low' => (600000, 15, 2.0),
      'high' => (3500000, 30, 1.0),
      _ => (1500000, 24, 1.0),
    };
    try {
      final senders = await peer.getSenders();
      for (final sender in senders) {
        final track = sender.track;
        if (track == null || track.kind != 'video') continue;
        if (!_screenTrackIds.contains(track.id)) continue;
        final params = sender.parameters;
        final encodings = params.encodings;
        if (encodings == null || encodings.isEmpty) continue;
        for (final enc in encodings) {
          enc.maxBitrate = maxBitrate;
          enc.maxFramerate = maxFps;
          enc.scaleResolutionDownBy = scaleDown;
        }
        await sender.setParameters(params);
      }
    } catch (e) {
      debugPrint('RDesk quality update failed ($mode): $e');
    }
  }

  void sendClipboard(String text) {
    if (text.isEmpty || text.length > 65536) return;
    if (ctl?.state != RTCDataChannelState.RTCDataChannelOpen) return;
    ctl!.send(RTCDataChannelMessage(
      jsonEncode({'k': 'clipboard', 'text': text}),
    ));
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
    // Pause and retain the user-approved MediaProjection track inside the
    // foreground service so subsequent sessions do not re-prompt until the
    // user stops sharing or Android revokes the projection.
    if (_screenCapture != null &&
        identical(_screenCapture, _sharedScreenCapture)) {
      try {
        _sharedScreenTrack?.enabled = false;
      } catch (_) {}
      if (_sharedScreenTrack != null) {
        _sharedScreenTrack!.onEnded = () {
          unawaited(HostSession.releaseSharedScreenCapture());
        };
      }
    } else {
      try {
        await Native.stopProjectionService();
      } catch (_) {
        // The Android service may already have stopped with the app/activity.
      }
      for (final stream in [_screenStream, _screenCapture]) {
        for (final track in stream?.getTracks() ?? <MediaStreamTrack>[]) {
          try {
            await track.stop();
          } catch (_) {}
        }
        try {
          await stream?.dispose();
        } catch (_) {}
      }
    }
    // Always stop and dispose per-session camera resources cleanly.
    for (final stream in [_cameraStream, _cameraCapture]) {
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
  final hasVideoTrack = ValueNotifier<bool>(false);
  final hasScreenTrack = ValueNotifier<bool>(false);
  final hasCameraTrack = ValueNotifier<bool>(false);
  final remoteLocation = ValueNotifier<LiveLocation?>(null);
  final streamPreset = ValueNotifier<String>('balanced');

  Future<void> start(Json? turn) async {
    try {
      await renderer.initialize();
      await cameraRenderer.initialize();
      await makePc(turn);
      connected.addListener(() {
        if (connected.value) {
          _connectTimeout?.cancel();
          final hasNonVideoCapability = caps.contains('location') ||
              caps.contains('audio') ||
              caps.contains('files');
          if ((caps.contains('view') || caps.contains('camera')) &&
              !hasNonVideoCapability) {
            _videoTimeout ??= Timer(const Duration(seconds: 25), () {
              final gotExpected =
                  (caps.contains('view') && hasScreenTrack.value) ||
                      (caps.contains('camera') && hasCameraTrack.value);
              if (!gotExpected && !ended) end('video_track_timeout');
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
          unawaited(Helper.setSpeakerphoneOn(true).catchError((_) {}));
          return;
        }
        if (e.track.kind != 'video') return;
        final stream = e.streams.isNotEmpty ? e.streams.first : null;
        // Android WebRTC may omit or rewrite the MediaStream id on a
        // camera-only session. In that case route the sole video track to the
        // camera renderer instead of leaving the camera stage waiting forever.
        final isCamera = stream?.id == 'rdesk-camera' ||
            (!caps.contains('view') && caps.contains('camera'));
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
        _videoTimeout?.cancel();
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

  /// Switches the remote host stream preset ('low', 'balanced', 'high').
  void setStreamQuality(String mode) {
    if (!const ['low', 'balanced', 'high'].contains(mode)) return;
    streamPreset.value = mode;
    if (ctl?.state != RTCDataChannelState.RTCDataChannelOpen) return;
    ctl!.send(
        RTCDataChannelMessage(jsonEncode({'k': 'quality', 'mode': mode})));
  }

  /// Sends local clipboard text to the remote device over the encrypted ctl channel.
  bool sendClipboard(String text) {
    if (!canControl ||
        text.isEmpty ||
        text.length > 65536 ||
        ctl?.state != RTCDataChannelState.RTCDataChannelOpen) {
      return false;
    }
    ctl!.send(RTCDataChannelMessage(
      jsonEncode({'k': 'clipboard', 'text': text}),
    ));
    return true;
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
    streamPreset.dispose();
  }
}
