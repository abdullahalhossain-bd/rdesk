import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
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
  Offset? _start;
  Offset? _last;
  DateTime? _startAt;

  Offset? _norm(Offset p, Size box) {
    final v = widget.session.renderer.value;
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
        if (!didPop && context.mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF080E0D),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0C1513),
          foregroundColor: Colors.white,
          titleSpacing: 4,
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(formatId(widget.peerId), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const Text('REMOTE DEVICE', style: TextStyle(color: Color(0xFF9DB2AA), fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
          ]),
          actions: [
            ValueListenableBuilder<String>(
              valueListenable: s.quality,
              builder: (_, q, __) {
                final active = q.startsWith('Connected') || q.startsWith('Good') || q.startsWith('Fair') || q.startsWith('Poor');
                final tint = active ? const Color(0xFF55D6A5) : const Color(0xFFE6B65C);
                return Center(child: Container(
                  margin: const EdgeInsets.only(right: 5),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: tint.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
                  child: Text(q, style: TextStyle(color: tint, fontSize: 11, fontWeight: FontWeight.w800)),
                ));
              },
            ),
            if (s.caps.contains('files')) IconButton(tooltip: 'Send file', onPressed: _sendFile, icon: const Icon(Icons.upload_file_rounded)),
            if (s.canControl) IconButton(tooltip: 'Type text remotely', onPressed: _typeText, icon: const Icon(Icons.keyboard_alt_outlined)),
            IconButton(tooltip: 'End session', onPressed: () => s.end('ended_by_user'), icon: const Icon(Icons.call_end_rounded, color: Color(0xFFFF777D))),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: LayoutBuilder(builder: (_, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                final n = _norm(d.localPosition, box.biggest);
                if (n != null) s.sendInput({'k': 'tap', 'x': n.dx, 'y': n.dy});
              },
              onLongPressStart: (d) {
                final n = _norm(d.localPosition, box.biggest);
                if (n != null) s.sendInput({'k': 'long', 'x': n.dx, 'y': n.dy});
              },
              onPanStart: (d) { _start = d.localPosition; _startAt = DateTime.now(); },
              onPanEnd: (_) => _finishSwipe(box.biggest),
              onPanUpdate: (d) => _last = d.localPosition,
              onPanCancel: () { _start = null; _last = null; },
              child: Stack(children: [
                Positioned.fill(child: ValueListenableBuilder<RTCVideoValue>(
                  valueListenable: s.renderer,
                  builder: (_, __, ___) => RTCVideoView(s.renderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain),
                )),
                Positioned.fill(child: ValueListenableBuilder<bool>(
                  valueListenable: s.connected,
                  builder: (_, connected, __) => ValueListenableBuilder<bool>(
                    valueListenable: s.hasVideoTrack,
                    builder: (_, hasVideo, ___) => hasVideo
                        ? const SizedBox.shrink()
                        : IgnorePointer(child: Container(
                            color: const Color(0xFF080E0D),
                            alignment: Alignment.center,
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              const SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2.4, color: Color(0xFF55D6A5))),
                              const SizedBox(height: 16),
                              Text(connected ? 'Connected · waiting for video' : 'Connecting to remote device', style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 7),
                              Text(connected ? 'Waiting for the first video frame' : 'Negotiating a secure media connection', style: TextStyle(color: Colors.white.withValues(alpha: .58), fontSize: 11)),
                            ]),
                          )),
                  ),
                )),
                Positioned(left: 14, bottom: 14, child: IgnorePointer(child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white.withValues(alpha: .12))),
                  child: const Row(children: [
                    Icon(Icons.touch_app_outlined, size: 14, color: Colors.white70),
                    SizedBox(width: 7),
                    Text('Tap · hold · swipe', style: TextStyle(color: Colors.white70, fontSize: 11)),
                  ]),
                ))),
              ]),
            )),
          ),
          ValueListenableBuilder<String>(
            valueListenable: s.files?.status ?? ValueNotifier(''),
            builder: (_, t, __) => t.isEmpty ? const SizedBox.shrink() : Container(
              width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              color: const Color(0xFF17231F),
              child: Text(t, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ),
          ),
          if (s.canControl) SafeArea(top: false, child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: const BoxDecoration(color: Color(0xFF0C1513), border: Border(top: BorderSide(color: Color(0xFF263832)))),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _navButton(Icons.arrow_back_rounded, 'Back', 'back'),
              _navButton(Icons.circle_outlined, 'Home', 'home'),
              _navButton(Icons.crop_square_rounded, 'Recents', 'recents'),
            ]),
          )),
        ]),
      ),
    );
  }

  Widget _navButton(IconData icon, String label, String action) => TextButton.icon(
    onPressed: () => widget.session.sendInput({'k': 'nav', 'a': action}),
    icon: Icon(icon, size: 18),
    label: Text(label),
    style: TextButton.styleFrom(foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11)),
  );

  void _finishSwipe(Size box) {
    final a = _start, b = _last, t = _startAt;
    _start = null;
    _last = null;
    if (a == null || b == null || t == null) return;
    final na = _norm(a, box), nb = _norm(b, box);
    if (na == null || nb == null) return;
    final ms = DateTime.now().difference(t).inMilliseconds.clamp(50, 3000);
    widget.session.sendInput({'k': 'swipe', 'x1': na.dx, 'y1': na.dy, 'x2': nb.dx, 'y2': nb.dy, 'ms': ms});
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
        content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(hintText: 'Enter text to send')),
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
