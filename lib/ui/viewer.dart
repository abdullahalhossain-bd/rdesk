import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../file_transfer.dart';
import '../protocol.dart';
import '../live_location.dart';
import '../rtc_session.dart';
import 'rdesk_ui.dart';

/// Viewer workspace: remote screen (primary), optional floating camera window,
/// remote camera view, remote control dock and session controls.
///
/// Layout, top to bottom:
///   1. Slim top bar   - peer id, control mode, source switch, files, status, end
///   2. Video stage    - takes all remaining space; overlays are non-blocking
///   3. Dock           - keyboard + device navigation (control) or flip (camera);
///                       hidden entirely in view-only mode to give space back.

/// Design tokens (graphite surfaces, single mint accent).
abstract final class _Ui {
  static const background = RDeskTokens.background;
  static const surface = RDeskTokens.surface;
  static const surfaceHigh = RDeskTokens.surfaceRaised;
  static const stroke = RDeskTokens.stroke;
  static const stage = Color(0xFF060909);
  static const text = RDeskTokens.foreground;
  static const muted = RDeskTokens.muted;
  static const accent = RDeskTokens.accent;
  static const warn = RDeskTokens.warning;
  static const danger = RDeskTokens.danger;

  /// Below this width, labels collapse to icon-only controls.
  static const compactWidth = 420.0;
}

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({super.key, required this.session, required this.peerId});
  final ViewerSession session;
  final String peerId;

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  Offset? _start;
  Offset? _last;
  DateTime? _startAt;

  /// True while the remote camera fills the stage.
  late bool _cameraMode;

  /// True while the floating camera window is shown over the screen.
  bool _showCameraWindow = false;

  /// Touch feedback marker, kept in a notifier so taps don't rebuild the stage.
  final ValueNotifier<_PulseEvent?> _pulse = ValueNotifier<_PulseEvent?>(null);
  int _pulseId = 0;

  /// Control hint that fades out shortly after the session opens.
  bool _hintVisible = true;
  Timer? _hintTimer;

  bool _confirmOpen = false;

  ViewerSession get _s => widget.session;

  bool get _hasBothSources =>
      _s.caps.contains('view') && _s.caps.contains('camera');
  RTCVideoRenderer get _activeRenderer =>
      _cameraMode ? _s.cameraRenderer : _s.renderer;
  ValueListenable<bool> get _activeTrack =>
      _cameraMode ? _s.hasCameraTrack : _s.hasScreenTrack;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _s.caps.contains('location') &&
          !_s.caps.contains('view') &&
          !_s.caps.contains('camera')) {
        _showLiveLocation();
      }
    });
    _cameraMode = !_s.caps.contains('view') && _s.caps.contains('camera');
    _hintTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _hintVisible = false);
    });
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  /// Maps a point in the stage to 0..1 coordinates of the rendered video,
  /// accounting for letterboxing. Returns null outside the video area.
  Offset? _norm(Offset p, Size box) {
    final v = _activeRenderer.value;
    if (v.width == 0 || v.height == 0) return null;
    final scale = math.min(box.width / v.width, box.height / v.height);
    final w = v.width * scale, h = v.height * scale;
    final left = (box.width - w) / 2, top = (box.height - h) / 2;
    final x = (p.dx - left) / w, y = (p.dy - top) / h;
    if (x < 0 || x > 1 || y < 0 || y > 1) return null;
    return Offset(x, y);
  }

  // ---------------------------------------------------------------- actions

  void _toggleSource() => setState(() {
        if (_cameraMode || _showCameraWindow) {
          _cameraMode = false;
          _showCameraWindow = false;
        } else {
          _showCameraWindow = true;
        }
      });

  void _expandCamera() => setState(() {
        _cameraMode = true;
        _showCameraWindow = false;
      });

  void _hideCameraWindow() => setState(() => _showCameraWindow = false);

  Future<void> _showLiveLocation() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _LiveLocationDialog(location: _s.remoteLocation),
    );
  }

  Future<void> _toggleVoice(bool enabled) async {
    try {
      await _s.setVoiceEnabled(enabled);
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Microphone unavailable: $error')),
        );
    }
  }

  void _sendPoint(String kind, Offset local, Size box) {
    final n = _norm(local, box);
    if (n == null) return;
    _s.sendInput({'k': kind, 'x': n.dx, 'y': n.dy});
    _pulse.value = _PulseEvent(++_pulseId, local, long: kind == 'long');
    HapticFeedback.selectionClick();
  }

  void _finishSwipe(Size box) {
    final a = _start, b = _last, t = _startAt;
    _start = null;
    _last = null;
    _startAt = null;
    if (a == null || b == null || t == null) return;
    final na = _norm(a, box), nb = _norm(b, box);
    if (na == null || nb == null) return;
    final ms = DateTime.now().difference(t).inMilliseconds.clamp(50, 3000);
    _s.sendInput({
      'k': 'swipe',
      'x1': na.dx,
      'y1': na.dy,
      'x2': nb.dx,
      'y2': nb.dy,
      'ms': ms,
    });
    _pulse.value = _PulseEvent(++_pulseId, b);
  }

  void _nav(String action) {
    HapticFeedback.selectionClick();
    _s.sendInput({'k': 'nav', 'a': action});
  }

  /// Asks for confirmation before ending the session, so a stray tap or back
  /// gesture can't drop the connection. [popAfter] mirrors the original
  /// back-gesture behaviour (end, then pop the route).
  Future<void> _confirmEnd({required bool popAfter}) async {
    if (_confirmOpen) return;
    if (!_s.ended) {
      _confirmOpen = true;
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => const _EndSessionDialog(),
      );
      _confirmOpen = false;
      if (ok != true || !mounted) return;
      await _s.end('ended_by_user');
    }
    if (popAfter && mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _sendFile() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    final file = files.first;
    final fileLength = file.lengthSync() ?? await file.length();
    if (fileLength == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not determine the selected file size')),
        );
      }
      return;
    }
    if (fileLength > maxFileBytes) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('File too large (max 25 MB)')),
        );
      }
      return;
    }
    final bytes = await file.readAsBytes();
    await _s.files?.send(file.name, bytes);
  }

  Future<void> _typeText() async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const _TypeTextDialog(),
    );
    if (!mounted) return;
    if (text != null && text.isNotEmpty) _s.sendInput({'k': 'text', 's': text});
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < _Ui.compactWidth;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmEnd(popAfter: true);
      },
      child: Scaffold(
        backgroundColor: _Ui.background,
        body: SafeArea(
          child: Column(
            children: [
              _topBar(compact),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                  child: _videoStage(),
                ),
              ),
              _dock(compact),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar(bool compact) {
    final s = _s;
    final controlling = !_cameraMode && s.canControl;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  formatId(widget.peerId),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _Ui.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                _ModeLabel(camera: _cameraMode, controlling: controlling),
              ],
            ),
          ),
          if (_hasBothSources)
            ValueListenableBuilder<bool>(
              valueListenable: s.hasCameraTrack,
              builder: (_, cameraReady, __) {
                final toScreen = _cameraMode || _showCameraWindow;
                return _PillButton(
                  icon: toScreen
                      ? Icons.desktop_windows_outlined
                      : Icons.videocam_outlined,
                  label: toScreen ? 'Screen' : 'Camera',
                  iconColor: !toScreen && cameraReady ? _Ui.accent : _Ui.text,
                  compact: compact,
                  onPressed: _toggleSource,
                );
              },
            ),
          if (compact &&
              (s.caps.contains('view') ||
                  s.caps.contains('control') ||
                  s.caps.contains('files') ||
                  s.caps.contains('audio') ||
                  s.caps.contains('location')))
            PopupMenuButton<String>(
              tooltip: 'Session tools',
              onSelected: (action) {
                switch (action) {
                  case 'voice':
                    _toggleVoice(!_s.voiceEnabled.value);
                    break;
                  case 'location':
                    _showLiveLocation();
                    break;
                  case 'file':
                    _sendFile();
                    break;
                }
              },
              itemBuilder: (context) => [
                if (s.caps.contains('audio'))
                  PopupMenuItem(
                    value: 'voice',
                    child: Row(children: [
                      Icon(
                          s.voiceEnabled.value
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          size: 19),
                      const SizedBox(width: 10),
                      Text(s.voiceEnabled.value
                          ? 'Mute microphone'
                          : 'Enable microphone'),
                    ]),
                  ),
                if (s.caps.contains('location'))
                  const PopupMenuItem(
                    value: 'location',
                    child: Row(children: [
                      Icon(Icons.location_on_outlined, size: 19),
                      SizedBox(width: 10),
                      Text('Live location'),
                    ]),
                  ),
                if (s.caps.contains('files'))
                  const PopupMenuItem(
                    value: 'file',
                    child: Row(children: [
                      Icon(Icons.upload_file_rounded, size: 19),
                      SizedBox(width: 10),
                      Text('Send file'),
                    ]),
                  ),
              ],
              icon: const Icon(Icons.more_horiz_rounded, color: _Ui.muted),
            )
          else ...[
            if (s.caps.contains('audio'))
              ValueListenableBuilder<bool>(
                valueListenable: s.voiceEnabled,
                builder: (_, enabled, __) => IconButton(
                  tooltip:
                      enabled ? 'Turn microphone off' : 'Enable microphone',
                  onPressed: () => _toggleVoice(!enabled),
                  icon: Icon(
                      enabled ? Icons.mic_rounded : Icons.mic_off_rounded,
                      color: enabled ? _Ui.accent : _Ui.muted,
                      size: 21),
                ),
              ),
            if (s.caps.contains('location'))
              IconButton(
                tooltip: 'View live location',
                onPressed: _showLiveLocation,
                icon: const Icon(Icons.location_on_outlined,
                    color: _Ui.muted, size: 21),
              ),
            if (s.caps.contains('files'))
              IconButton(
                tooltip: 'Send file',
                onPressed: _sendFile,
                icon: const Icon(Icons.upload_file_rounded,
                    color: _Ui.muted, size: 22),
              ),
          ],
          const SizedBox(width: 6),
          _StatusBadge(session: s),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'End session',
            onPressed: () => _confirmEnd(popAfter: false),
            style: IconButton.styleFrom(
              foregroundColor: _Ui.danger,
              backgroundColor: _Ui.danger.withValues(alpha: .12),
            ),
            icon: const Icon(Icons.call_end_rounded, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _videoStage() {
    final s = _s;
    final controllable = !_cameraMode && s.canControl;
    return LayoutBuilder(
      builder: (context, constraints) {
        final reduceMotion = MediaQuery.of(context).disableAnimations;
        final motionDuration =
            reduceMotion ? Duration.zero : const Duration(milliseconds: 220);
        final box = constraints.biggest;
        final pipWidth = math.min(180.0, math.max(108.0, box.width * .3));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: controllable
              ? (d) => _sendPoint('tap', d.localPosition, box)
              : null,
          onLongPressStart: controllable
              ? (d) => _sendPoint('long', d.localPosition, box)
              : null,
          onPanStart: controllable
              ? (d) {
                  _start = d.localPosition;
                  _last = null;
                  _startAt = DateTime.now();
                }
              : null,
          onPanUpdate: controllable ? (d) => _last = d.localPosition : null,
          onPanEnd: controllable ? (_) => _finishSwipe(box) : null,
          onPanCancel: () {
            _start = null;
            _last = null;
            _startAt = null;
          },
          child: AnimatedContainer(
            duration: motionDuration,
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: _Ui.stage,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: controllable
                    ? _Ui.accent.withValues(alpha: .38)
                    : _Ui.stroke,
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Both renderers live in the session; swapping which one is
                // shown never stops either stream.
                ValueListenableBuilder<RTCVideoValue>(
                  valueListenable: _activeRenderer,
                  builder: (_, __, ___) => RTCVideoView(
                    _activeRenderer,
                    key: ValueKey<bool>(_cameraMode),
                    objectFit:
                        RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                  ),
                ),
                Positioned.fill(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _activeTrack,
                    builder: (_, hasVideo, __) => AnimatedSwitcher(
                      duration: motionDuration,
                      child: hasVideo
                          ? const SizedBox.shrink(key: ValueKey('video'))
                          : _WaitingOverlay(
                              key: const ValueKey('waiting'),
                              connected: s.connected,
                              camera: _cameraMode,
                            ),
                    ),
                  ),
                ),
                _TapPulseLayer(events: _pulse),
                Positioned(
                  top: 10,
                  left: 10,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.width * .55),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_cameraMode)
                          const _OverlayChip(
                            icon: Icons.fiber_manual_record,
                            iconColor: _Ui.danger,
                            iconSize: 10,
                            text: 'Camera live',
                          ),
                        if (s.files != null)
                          _FileStatusChip(status: s.files!.status),
                      ],
                    ),
                  ),
                ),
                if (_hasBothSources)
                  Positioned(
                    top: 10,
                    right: 10,
                    width: pipWidth,
                    height: pipWidth * 4 / 3,
                    child: AnimatedSwitcher(
                      duration: motionDuration,
                      switchInCurve: Curves.easeOutCubic,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale:
                              Tween<double>(begin: .88, end: 1).animate(anim),
                          alignment: Alignment.topRight,
                          child: child,
                        ),
                      ),
                      child: _showCameraWindow && !_cameraMode
                          ? _CameraPip(
                              key: const ValueKey('pip'),
                              renderer: s.cameraRenderer,
                              hasTrack: s.hasCameraTrack,
                              onExpand: _expandCamera,
                              onClose: _hideCameraWindow,
                            )
                          : const SizedBox.shrink(key: ValueKey('no-pip')),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 12,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 300),
                      opacity: controllable && _hintVisible ? 1 : 0,
                      child: const Center(
                        child: _OverlayChip(
                          icon: Icons.touch_app_rounded,
                          text: 'Tap, hold or swipe to control',
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Bottom dock. Hidden in view-only mode so the screen gets the space.
  Widget _dock(bool compact) {
    final s = _s;
    if (!_cameraMode && !s.canControl) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: const BoxDecoration(
        color: _Ui.surface,
        border: Border(top: BorderSide(color: _Ui.stroke)),
      ),
      child: _cameraMode ? _cameraDock() : _controlDock(compact),
    );
  }

  Widget _controlDock(bool compact) => Row(
        children: [
          _PillButton(
            icon: Icons.keyboard_alt_outlined,
            label: 'Keyboard',
            compact: compact,
            onPressed: _typeText,
          ),
          const Spacer(),
          _PillButton(
            icon: Icons.arrow_back_rounded,
            label: 'Back',
            compact: compact,
            onPressed: () => _nav('back'),
          ),
          const SizedBox(width: 6),
          _PillButton(
            icon: Icons.circle_outlined,
            label: 'Home',
            compact: compact,
            onPressed: () => _nav('home'),
          ),
          const SizedBox(width: 6),
          _PillButton(
            icon: Icons.crop_square_rounded,
            label: 'Recents',
            compact: compact,
            onPressed: () => _nav('recents'),
          ),
        ],
      );

  Widget _cameraDock() => Row(
        children: [
          const Icon(Icons.privacy_tip_outlined, color: _Ui.accent, size: 18),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Camera access is active. The device owner can stop it at any time.',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: _Ui.muted, fontSize: 12, height: 1.3),
            ),
          ),
          const SizedBox(width: 10),
          ValueListenableBuilder<bool>(
            valueListenable: _s.connected,
            builder: (_, connected, __) => _PillButton(
              icon: Icons.cameraswitch_outlined,
              label: 'Flip',
              onPressed: connected ? _s.switchRemoteCamera : null,
            ),
          ),
        ],
      );
}

// ============================================================ private widgets

class _PulseEvent {
  const _PulseEvent(this.id, this.offset, {this.long = false});
  final int id;
  final Offset offset;
  final bool long;
}

/// Expanding ring drawn where a remote tap, hold or swipe lands.
class _TapPulseLayer extends StatelessWidget {
  const _TapPulseLayer({required this.events});
  final ValueListenable<_PulseEvent?> events;

  static const _radius = 26.0;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations)
      return const SizedBox.shrink();
    return Positioned.fill(
      child: IgnorePointer(
        child: ValueListenableBuilder<_PulseEvent?>(
          valueListenable: events,
          builder: (_, e, __) {
            if (e == null) return const SizedBox.shrink();
            return Stack(
              children: [
                Positioned(
                  left: e.offset.dx - _radius,
                  top: e.offset.dy - _radius,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey<int>(e.id),
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: Duration(milliseconds: e.long ? 650 : 420),
                    curve: Curves.easeOut,
                    builder: (_, t, __) => Opacity(
                      opacity: 1 - t,
                      child: Transform.scale(
                        scale: .5 + .7 * t,
                        child: Container(
                          width: _radius * 2,
                          height: _radius * 2,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _Ui.accent.withValues(alpha: .16),
                            border: Border.all(
                              color: _Ui.accent,
                              width: e.long ? 3 : 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Subtitle under the peer id that states what the viewer can do right now.
class _ModeLabel extends StatelessWidget {
  const _ModeLabel({required this.camera, required this.controlling});
  final bool camera;
  final bool controlling;

  @override
  Widget build(BuildContext context) {
    final (icon, label, color) = camera
        ? (Icons.videocam_outlined, 'Remote camera', _Ui.muted)
        : controlling
            ? (Icons.touch_app_rounded, 'Remote control', _Ui.accent)
            : (Icons.visibility_outlined, 'View only', _Ui.muted);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

/// Connection state and link quality.
class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.session});
  final ViewerSession session;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([session.quality, session.connected]),
        builder: (_, __) {
          final connected = session.connected.value;
          final quality = session.quality.value;
          final hasQuality = quality.startsWith('Good') ||
              quality.startsWith('Fair') ||
              quality.startsWith('Poor');
          final color = !connected
              ? _Ui.warn
              : quality.startsWith('Poor')
                  ? _Ui.danger
                  : quality.startsWith('Fair')
                      ? _Ui.warn
                      : _Ui.accent;
          final label = hasQuality ? quality : (connected ? 'Live' : 'Linking');
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration:
                      BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          );
        },
      );
}

/// Single pill-button style shared by the top bar and docks. Collapses to
/// icon-only when [compact]; the label stays available as a tooltip.
class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.compact = false,
    this.iconColor = _Ui.text,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool compact;
  final Color iconColor;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: AnimatedOpacity(
          duration: MediaQuery.of(context).disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 150),
          opacity: onPressed == null ? .4 : 1,
          child: Material(
            color: _Ui.surfaceHigh,
            clipBehavior: Clip.antiAlias,
            shape: const StadiumBorder(side: BorderSide(color: _Ui.stroke)),
            child: InkWell(
              onTap: onPressed,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 18, color: iconColor),
                      if (!compact) ...[
                        const SizedBox(width: 7),
                        Text(
                          label,
                          style: const TextStyle(
                            color: _Ui.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Small translucent label drawn over the video.
class _OverlayChip extends StatelessWidget {
  const _OverlayChip({
    required this.icon,
    required this.text,
    this.iconColor = _Ui.text,
    this.iconSize = 14,
  });

  final IconData icon;
  final String text;
  final Color iconColor;
  final double iconSize;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: _Ui.background.withValues(alpha: .78),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withValues(alpha: .10)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: iconSize, color: iconColor),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _Ui.text,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
}

/// File transfer status, shown over the stage only while there is something to say
/// (so showing or hiding it never resizes the video).
class _FileStatusChip extends StatelessWidget {
  const _FileStatusChip({required this.status});
  final ValueListenable<String> status;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
        valueListenable: status,
        builder: (_, value, __) => value.isEmpty
            ? const SizedBox.shrink()
            : _OverlayChip(
                icon: Icons.swap_vert_rounded,
                iconColor: _Ui.accent,
                text: value,
              ),
      );
}

/// Floating camera window. Tap the preview to expand; X hides it.
class _CameraPip extends StatelessWidget {
  const _CameraPip({
    super.key,
    required this.renderer,
    required this.hasTrack,
    required this.onExpand,
    required this.onClose,
  });

  final RTCVideoRenderer renderer;
  final ValueListenable<bool> hasTrack;
  final VoidCallback onExpand;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onExpand,
        // Claim drags so they don't leak through as swipes on the screen below.
        onPanUpdate: (_) {},
        child: Container(
          decoration: BoxDecoration(
            color: _Ui.surface,
            borderRadius: BorderRadius.circular(14),
            border:
                Border.all(color: _Ui.accent.withValues(alpha: .7), width: 1.2),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ValueListenableBuilder<RTCVideoValue>(
                valueListenable: renderer,
                builder: (_, __, ___) => RTCVideoView(
                  renderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: hasTrack,
                builder: (_, ready, __) => ready
                    ? const SizedBox.shrink()
                    : Container(
                        color: _Ui.surface,
                        alignment: Alignment.center,
                        child: const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: _Ui.accent,
                              ),
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Camera starting',
                              style: TextStyle(color: _Ui.muted, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        _Ui.background.withValues(alpha: .8)
                      ],
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.open_in_full_rounded,
                          size: 12, color: _Ui.text),
                      SizedBox(width: 5),
                      Text(
                        'Tap to expand',
                        style: TextStyle(
                          color: _Ui.text,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: Tooltip(
                  message: 'Hide camera',
                  child: InkWell(
                    onTap: onClose,
                    customBorder: const CircleBorder(),
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: _Ui.background.withValues(alpha: .7),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.close_rounded,
                          size: 15, color: _Ui.text),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

class _WaitingOverlay extends StatelessWidget {
  const _WaitingOverlay(
      {super.key, required this.connected, required this.camera});
  final ValueListenable<bool> connected;
  final bool camera;

  @override
  Widget build(BuildContext context) => Container(
        color: _Ui.background,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: ValueListenableBuilder<bool>(
          valueListenable: connected,
          builder: (_, isConnected, __) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                camera
                    ? Icons.videocam_outlined
                    : Icons.desktop_windows_outlined,
                size: 34,
                color: _Ui.muted,
              ),
              const SizedBox(height: 14),
              Text(
                isConnected ? 'Waiting for video' : 'Connecting to device',
                style: const TextStyle(
                  color: _Ui.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isConnected
                    ? 'The media stream is being prepared.'
                    : 'Establishing an encrypted media connection.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: _Ui.muted, fontSize: 12),
              ),
              const SizedBox(height: 18),
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: _Ui.accent),
              ),
            ],
          ),
        ),
      );
}

class _EndSessionDialog extends StatelessWidget {
  const _EndSessionDialog();

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: _Ui.surfaceHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'End this session?',
          style: TextStyle(
              color: _Ui.text, fontSize: 18, fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'The remote connection will close and you will stop seeing the device.',
          style: TextStyle(color: _Ui.muted, fontSize: 14, height: 1.35),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay connected',
                style: TextStyle(color: _Ui.muted)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: _Ui.danger,
              foregroundColor: _Ui.background,
            ),
            child: const Text('End session'),
          ),
        ],
      );
}

/// Owns its controller so it is disposed with the dialog, not while the
/// dialog's exit animation is still running.
class _TypeTextDialog extends StatefulWidget {
  const _TypeTextDialog();

  @override
  State<_TypeTextDialog> createState() => _TypeTextDialogState();
}

class _TypeTextDialogState extends State<_TypeTextDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: _Ui.surfaceHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Type on remote device',
          style: TextStyle(
              color: _Ui.text, fontSize: 18, fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: _controller,
          autofocus: true,
          cursorColor: _Ui.accent,
          style: const TextStyle(color: _Ui.text),
          textInputAction: TextInputAction.send,
          onSubmitted: (value) => Navigator.pop(context, value),
          decoration: InputDecoration(
            hintText: 'Text to send',
            hintStyle: const TextStyle(color: _Ui.muted),
            filled: true,
            fillColor: _Ui.background,
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: _Ui.stroke),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: _Ui.accent, width: 1.4),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(color: _Ui.muted)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _controller.text),
            style: FilledButton.styleFrom(
              backgroundColor: _Ui.accent,
              foregroundColor: _Ui.background,
            ),
            child: const Text('Send'),
          ),
        ],
      );
}

class _LiveLocationDialog extends StatelessWidget {
  const _LiveLocationDialog({required this.location});
  final ValueListenable<LiveLocation?> location;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Live device location'),
        content: SizedBox(
          width:
              math.min(MediaQuery.sizeOf(context).width * .82, 420).toDouble(),
          child: ValueListenableBuilder<LiveLocation?>(
            valueListenable: location,
            builder: (_, fix, __) {
              if (fix == null) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.location_searching, size: 34),
                    SizedBox(height: 12),
                    Text('Waiting for the device owner to share location.'),
                  ]),
                );
              }
              final updated =
                  DateTime.fromMillisecondsSinceEpoch(fix.timestamp).toLocal();
              return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _LiveLocationMap(location: fix),
                    const SizedBox(height: 10),
                    Text(
                        fix.lastKnown
                            ? 'Last known location'
                            : 'Current location',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('Accuracy ±${fix.accuracy.round()} m',
                        style: const TextStyle(fontSize: 12)),
                    Text(
                        '${fix.latitude.toStringAsFixed(6)}, ${fix.longitude.toStringAsFixed(6)}',
                        style: const TextStyle(fontSize: 12)),
                    Text(
                        'Updated ${TimeOfDay.fromDateTime(updated).format(context)}',
                        style:
                            const TextStyle(fontSize: 12, color: Colors.grey)),
                  ]);
            },
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'))
        ],
      );
}

class _LiveLocationMap extends StatelessWidget {
  const _LiveLocationMap({required this.location});
  final LiveLocation location;

  @override
  Widget build(BuildContext context) {
    const zoom = 15, tileSize = 256.0;
    final scale = math.pow(2.0, zoom).toDouble();
    final lat = location.latitude.clamp(-85.05112878, 85.05112878).toDouble() *
        math.pi /
        180;
    final longitude =
        location.longitude.clamp(-179.999999, 179.999999).toDouble();
    final worldX = (longitude + 180) / 360 * scale;
    final worldY =
        (1 - math.log(math.tan(lat) + 1 / math.cos(lat)) / math.pi) / 2 * scale;
    final tileX = worldX.floor(), tileY = worldY.floor();
    final px = (worldX - tileX) * tileSize, py = (worldY - tileY) * tileSize;
    final centerX = tileSize + px, centerY = tileSize + py;
    return SizedBox(
      height: 250,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: LayoutBuilder(builder: (context, _) {
          final dx = 384 - centerX;
          final dy = 384 - centerY;
          return Stack(children: [
            Positioned.fill(child: ColoredBox(color: Colors.black12)),
            Center(
              child: Transform.translate(
                offset: Offset(dx, dy),
                child: SizedBox(
                  width: 768,
                  height: 768,
                  child: Stack(children: [
                    for (var x = -1; x <= 1; x++)
                      for (var y = -1; y <= 1; y++)
                        Positioned(
                          left: (x + 1) * tileSize,
                          top: (y + 1) * tileSize,
                          width: tileSize,
                          height: tileSize,
                          child: Image.network(
                            'https://tile.openstreetmap.org/$zoom/${((tileX + x) % scale.toInt() + scale.toInt()) % scale.toInt()}/${(tileY + y).clamp(0, scale.toInt() - 1)}.png',
                            fit: BoxFit.cover,
                            headers: const {
                              'User-Agent':
                                  'RDesk/0.1.0 (+https://github.com/abdullahalhossain-bd/rdesk)'
                            },
                            errorBuilder: (_, __, ___) =>
                                const ColoredBox(color: Color(0xFFE8E5DD)),
                          ),
                        ),
                  ]),
                ),
              ),
            ),
            const Center(
              child: Padding(
                padding: EdgeInsets.only(bottom: 18),
                child:
                    Icon(Icons.location_on, color: Color(0xFFD84343), size: 38),
              ),
            ),
            const Positioned(
              right: 6,
              bottom: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                    color: Colors.white70,
                    borderRadius: BorderRadius.all(Radius.circular(4))),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  child: Text('© OpenStreetMap contributors',
                      style: TextStyle(color: Colors.black87, fontSize: 9)),
                ),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}
