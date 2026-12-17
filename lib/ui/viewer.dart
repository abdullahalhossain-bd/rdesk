import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../protocol.dart';
import '../rtc_session.dart';

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({super.key, required this.session, required this.peerId});
  final ViewerSession session;
  final String peerId;

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  static const _background = Color(0xFF080D0C);
  static const _surface = Color(0xFF111A18);
  static const _muted = Color(0xFF9BAEA7);
  static const _accent = Color(0xFF55D6A5);

  Offset? _start;
  Offset? _last;
  DateTime? _startAt;
  late bool _cameraMode;
  bool _showCameraWindow = false;

  bool get _hasBothSources =>
      widget.session.caps.contains('view') && widget.session.caps.contains('camera');
  RTCVideoRenderer get _activeRenderer =>
      _cameraMode ? widget.session.cameraRenderer : widget.session.renderer;
  ValueListenable<bool> get _activeTrack =>
      _cameraMode ? widget.session.hasCameraTrack : widget.session.hasScreenTrack;

  @override
  void initState() {
    super.initState();
    _cameraMode = !widget.session.caps.contains('view') &&
        widget.session.caps.contains('camera');
  }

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

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && !s.ended) await s.end('ended_by_user');
        if (!didPop && context.mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: Column(
            children: [
              _header(),

              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: _videoStage(),
                ),
              ),
              if (_cameraMode) _cameraFooter() else _controlFooter(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final s = widget.session;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Icon(Icons.devices_other_rounded, color: _muted, size: 21),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatId(widget.peerId),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _cameraMode ? 'REMOTE CAMERA' : 'REMOTE SCREEN CONTROL',
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                  ),
                ),
              ],
            ),
          ),
          if (s.caps.contains('files'))
            IconButton(
              tooltip: 'Send file',
              onPressed: _sendFile,
              icon: const Icon(Icons.upload_file_rounded, color: Colors.white70),
            ),
          if (!_cameraMode && s.canControl)
            IconButton(
              tooltip: 'Type text remotely',
              onPressed: _typeText,
              icon: const Icon(Icons.keyboard_alt_outlined, color: Colors.white70),
            ),
          const SizedBox(width: 4),
          _connectionBadge(),
          const SizedBox(width: 6),
          IconButton.filledTonal(
            tooltip: 'End session',
            style: IconButton.styleFrom(
              backgroundColor: const Color(0xFF3A2022),
              foregroundColor: const Color(0xFFFF858A),
            ),
            onPressed: () => s.end('ended_by_user'),
            icon: const Icon(Icons.call_end_rounded, size: 19),
          ),
        ],
      ),
    );
  }

  Widget _sourceSwitcher() => Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
        child: Row(children: [
          Expanded(
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, icon: Icon(Icons.screen_share_outlined), label: Text('Screen')),
                ButtonSegment(value: true, icon: Icon(Icons.camera_alt_outlined), label: Text('Camera')),
              ],
              selected: {_cameraMode},
              onSelectionChanged: (value) => setState(() {
                _cameraMode = value.first;
                _start = null;
                _last = null;
              }),
            ),
          ),
        ]),
      );

  Widget _connectionBadge() => ValueListenableBuilder<String>(
        valueListenable: widget.session.quality,
        builder: (_, quality, __) {
          final connected = widget.session.connected.value;
          final color = connected ? _accent : const Color(0xFFE6B65C);
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(
                  quality.startsWith('Good') ||
                          quality.startsWith('Fair') ||
                          quality.startsWith('Poor')
                      ? quality
                      : connected
                          ? 'LIVE'
                          : 'LINKING',
                  style: TextStyle(
                    color: color,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .5,
                  ),
                ),
              ],
            ),
          );
        },
      );

  Widget _videoStage() {
    final s = widget.session;
    return LayoutBuilder(
      builder: (_, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: _cameraMode || !s.canControl
            ? null
            : (d) {
                final n = _norm(d.localPosition, box.biggest);
                if (n != null) s.sendInput({'k': 'tap', 'x': n.dx, 'y': n.dy});
              },
        onLongPressStart: _cameraMode || !s.canControl
            ? null
            : (d) {
                final n = _norm(d.localPosition, box.biggest);
                if (n != null) s.sendInput({'k': 'long', 'x': n.dx, 'y': n.dy});
              },
        onPanStart: _cameraMode || !s.canControl
            ? null
            : (d) {
                _start = d.localPosition;
                _startAt = DateTime.now();
              },
        onPanEnd: _cameraMode || !s.canControl ? null : (_) => _finishSwipe(box.biggest),
        onPanUpdate: _cameraMode || !s.canControl ? null : (d) => _last = d.localPosition,
        onPanCancel: () {
          _start = null;
          _last = null;
        },
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: const Color(0xFF030605),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white.withValues(alpha: .09)),
            boxShadow: const [
              BoxShadow(color: Color(0x44000000), blurRadius: 28, offset: Offset(0, 12)),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ValueListenableBuilder<RTCVideoValue>(
                valueListenable: _activeRenderer,
                builder: (_, __, ___) => RTCVideoView(
                  _activeRenderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: _activeTrack,
                builder: (_, hasVideo, __) => hasVideo
                    ? const SizedBox.shrink()
                    : _waitingOverlay(),
              ),
              if (_hasBothSources)
                Positioned(
                  top: 12,
                  right: 12,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: s.hasCameraTrack,
                    builder: (_, cameraReady, __) => Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() {
                          if (_cameraMode || _showCameraWindow) {
                            _cameraMode = false;
                            _showCameraWindow = false;
                          } else {
                            _showCameraWindow = true;
                          }
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: const Color(0xDD111A18),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _showCameraWindow ? Icons.screen_share_outlined : Icons.camera_alt_rounded,
                                color: cameraReady ? _accent : _muted,
                                size: 17,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                _showCameraWindow ? 'Screen' : 'Camera',
                                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_hasBothSources && _showCameraWindow)
                Positioned(
                  right: 12,
                  top: 58,
                  width: 148,
                  height: 190,
                  child: GestureDetector(
                    onTap: () => setState(() => _cameraMode = true),
                    child: Container(
                      decoration: BoxDecoration(
                        color: _surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _accent, width: 1.4),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 8)),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ValueListenableBuilder<RTCVideoValue>(
                            valueListenable: s.cameraRenderer,
                            builder: (_, __, ___) => RTCVideoView(
                              s.cameraRenderer,
                              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                            ),
                          ),
                          ValueListenableBuilder<bool>(
                            valueListenable: s.hasCameraTrack,
                            builder: (_, ready, __) => ready
                                ? const SizedBox.shrink()
                                : Container(
                                    color: _surface,
                                    alignment: Alignment.center,
                                    child: const Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.videocam_outlined, color: _muted, size: 25),
                                        SizedBox(height: 7),
                                        Text('Camera starting', style: TextStyle(color: Colors.white, fontSize: 10)),
                                      ],
                                    ),
                                  ),
                          ),
                          Positioned(
                            left: 7,
                            right: 7,
                            bottom: 7,
                            child: Row(
                              children: [
                                const Expanded(
                                  child: Text('REMOTE CAMERA', style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: .6)),
                                ),
                                InkWell(
                                  onTap: () => setState(() {
                                    _showCameraWindow = false;
                                    _cameraMode = false;
                                  }),
                                  child: const Padding(
                                    padding: EdgeInsets.all(5),
                                    child: Icon(Icons.screen_share_outlined, color: Colors.white, size: 17),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              if (!_cameraMode && s.canControl)
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .62),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: Colors.white.withValues(alpha: .12)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.touch_app_rounded, size: 15, color: Colors.white70),
                          SizedBox(width: 7),
                          Text(
                            'Tap  ·  hold  ·  swipe',
                            style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_cameraMode)
                Positioned(
                  top: 12,
                  left: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF401E22).withValues(alpha: .88),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.fiber_manual_record, size: 9, color: Color(0xFFFF858A)),
                        SizedBox(width: 6),
                        Text('CAMERA LIVE', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _waitingOverlay() => Container(
        color: const Color(0xFF080D0C),
        alignment: Alignment.center,
        child: ValueListenableBuilder<bool>(
          valueListenable: widget.session.connected,
          builder: (_, connected, __) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_outlined, size: 36, color: _muted),
              const SizedBox(height: 14),
              Text(
                connected ? 'Waiting for video' : 'Connecting to device',
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                connected ? 'The media stream is being prepared.' : 'Establishing an encrypted media connection.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: _muted, fontSize: 11),
              ),
              const SizedBox(height: 16),
              const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: _accent)),
            ],
          ),
        ),
      );

  Widget _cameraFooter() => SafeArea(
        top: false,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
          decoration: const BoxDecoration(
            color: _surface,
            border: Border(top: BorderSide(color: Color(0xFF263832))),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  const Icon(Icons.privacy_tip_outlined, color: _accent, size: 19),
                  const SizedBox(width: 9),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Camera access is active', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                        SizedBox(height: 3),
                        Text('The device owner can stop the camera at any time.', style: TextStyle(color: _muted, fontSize: 10)),
                      ],
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: widget.session.connected,
                    builder: (_, connected, __) => FilledButton.tonalIcon(
                      onPressed: connected ? widget.session.switchRemoteCamera : null,
                      icon: const Icon(Icons.cameraswitch_outlined, size: 17),
                      label: const Text('Flip'),
                      style: FilledButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: const Color(0xFF263832),
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.session.files != null) _fileStatus(),
            ],
          ),
        ),
      );

  Widget _controlFooter() => SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: const BoxDecoration(
            color: _surface,
            border: Border(top: BorderSide(color: Color(0xFF263832))),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.session.canControl)
                Row(
                  children: [
                    const Expanded(
                      child: Text('DEVICE NAVIGATION', style: TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1.3)),
                    ),
                    _navButton(Icons.arrow_back_rounded, 'Back', 'back'),
                    const SizedBox(width: 7),
                    _navButton(Icons.circle_outlined, 'Home', 'home'),
                    const SizedBox(width: 7),
                    _navButton(Icons.crop_square_rounded, 'Recent', 'recents'),
                  ],
                )
              else
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('VIEW ONLY', style: TextStyle(color: _muted, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1.3)),
                ),
              if (widget.session.files != null) _fileStatus(),
            ],
          ),
        ),
      );

  Widget _navButton(IconData icon, String label, String action) => OutlinedButton.icon(
        onPressed: () => widget.session.sendInput({'k': 'nav', 'a': action}),
        icon: Icon(icon, size: 16),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Color(0xFF35463F)),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
      );

  Widget _fileStatus() => ValueListenableBuilder<String>(
        valueListenable: widget.session.files!.status,
        builder: (_, status, __) => status.isEmpty
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(status, style: const TextStyle(color: _muted, fontSize: 10)),
                ),
              ),
      );

  void _finishSwipe(Size box) {
    final a = _start, b = _last, t = _startAt;
    _start = null;
    _last = null;
    _startAt = null;
    if (a == null || b == null || t == null) return;
    final na = _norm(a, box), nb = _norm(b, box);
    if (na == null || nb == null) return;
    final ms = DateTime.now().difference(t).inMilliseconds.clamp(50, 3000);
    widget.session.sendInput({
      'k': 'swipe',
      'x1': na.dx,
      'y1': na.dy,
      'x2': nb.dx,
      'y2': nb.dy,
      'ms': ms,
    });
  }

  Future<void> _sendFile() async {
    final files = await FilePicker.pickFiles();
    final file = files.firstOrNull;
    if (file == null) return;
    final bytes = await file.readAsBytes();
    await widget.session.files?.send(file.name, bytes);
  }

  Future<void> _typeText() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Type on remote device'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Enter text to send'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Send text')),
        ],
      ),
    );
    controller.dispose();
    if (text != null && text.isNotEmpty) widget.session.sendInput({'k': 'text', 's': text});
  }
}
