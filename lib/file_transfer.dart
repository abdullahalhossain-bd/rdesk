import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as c;
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';

const maxFileBytes =
    25 * 1024 * 1024; // bounded in-memory transfer limit (sender and receiver)
const _chunk = 16 * 1024;

String safeFileName(String name) {
  var n = name
      .split(RegExp(r'[\\/]'))
      .last
      .replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
  n = n.replaceFirst(RegExp(r'^\.+'), '');
  return n.isEmpty ? 'file' : n;
}

Future<Directory> receivedDir() async {
  final base = await getApplicationDocumentsDirectory();
  final d = Directory('${base.path}/received');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

/// Chunked, hash-verified transfer over a WebRTC data channel (already DTLS-encrypted).
class FileTransfer {
  FileTransfer(this.dc, {required this.allowed}) {
    dc.onMessage = _onMessage;
  }
  final RTCDataChannel dc;
  final bool allowed; // the 'files' capability was granted for this session
  final status = ValueNotifier<String>('');
  final progress = ValueNotifier<double?>(null);

  String? _name, _hash;
  int _size = 0;
  BytesBuilder? _buf;
  Future<void> _sendQueue = Future<void>.value();
  bool _disposed = false;
  bool _finishing = false;
  Timer? _receiveTimeout;

  void _armReceiveTimeout() {
    _receiveTimeout?.cancel();
    _receiveTimeout = Timer(const Duration(minutes: 5), () {
      if (!_disposed && _buf != null) _abort('transfer timed out');
    });
  }

  Future<void> send(String name, Uint8List bytes) {
    final task = _sendQueue.then((_) => _sendFile(name, bytes));
    _sendQueue = task.catchError((Object _) {});
    return task;
  }

  Future<void> _sendFile(String name, Uint8List bytes) async {
    if (_disposed) throw StateError('File transfer is closed');
    if (!allowed) {
      status.value = 'File transfer not permitted in this session';
      return;
    }
    if (bytes.length > maxFileBytes) {
      status.value = 'File too large (max 25 MB)';
      return;
    }
    if (dc.state != RTCDataChannelState.RTCDataChannelOpen)
      throw StateError('File transfer channel is not open');
    final safeName = safeFileName(name);
    final hash = c.sha256.convert(bytes).toString();
    progress.value = 0;
    dc.send(RTCDataChannelMessage(jsonEncode({
      'k': 'start',
      'name': safeName,
      'size': bytes.length,
      'sha256': hash
    })));
    for (var off = 0; off < bytes.length; off += _chunk) {
      while ((dc.bufferedAmount ?? 0) > (1 << 20)) {
        if (_disposed || dc.state != RTCDataChannelState.RTCDataChannelOpen)
          throw StateError('File transfer channel closed during send');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      if (_disposed || dc.state != RTCDataChannelState.RTCDataChannelOpen)
        throw StateError('File transfer channel closed during send');
      final end = off + _chunk > bytes.length ? bytes.length : off + _chunk;
      dc.send(RTCDataChannelMessage.fromBinary(
          Uint8List.sublistView(bytes, off, end)));
      progress.value = end / bytes.length;
      status.value = 'Sending $safeName: ${(end * 100 ~/ bytes.length)}%';
    }
    if (bytes.isEmpty) progress.value = 1;
    if (_disposed || dc.state != RTCDataChannelState.RTCDataChannelOpen)
      throw StateError('File transfer channel closed before completion');
    dc.send(RTCDataChannelMessage(jsonEncode({'k': 'end'})));
    progress.value = 1;
    status.value = 'Sent $safeName';
  }

  void _onMessage(RTCDataChannelMessage m) {
    if (!allowed || _disposed) return;
    try {
      if (m.isBinary) {
        if (_buf == null) return;
        _buf!.add(m.binary);
        _armReceiveTimeout();
        if (_buf!.length > _size) {
          _abort('received more data than announced');
          return;
        }
        progress.value = _size == 0 ? 1 : _buf!.length / _size;
        status.value = 'Receiving $_name: ${(progress.value! * 100).round()}%';
        return;
      }
      final decoded = jsonDecode(m.text);
      if (decoded is! Map<String, dynamic>) {
        _abort('invalid transfer message');
        return;
      }
      final j = decoded;
      if (j['k'] == 'start') {
        if (_finishing) {
          _abort('previous transfer is still being saved');
          return;
        }
        final size = j['size'], hash = j['sha256'], name = j['name'];
        if (size is! int ||
            size < 0 ||
            size > maxFileBytes ||
            name is! String ||
            name.isEmpty ||
            name.length > 240 ||
            hash is! String ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
          _abort('invalid file header');
          return;
        }
        if (_buf != null)
          _abort('previous transfer replaced by a new transfer');
        _name = safeFileName(name);
        _size = size;
        _hash = hash;
        _buf = BytesBuilder(copy: false);
        _armReceiveTimeout();
        progress.value = 0;
        status.value = 'Receiving $_name...';
      } else if (j['k'] == 'end') {
        if (_buf == null) {
          _abort('unexpected transfer end');
          return;
        }
        _receiveTimeout?.cancel();
        _receiveTimeout = null;
        unawaited(_finish());
      } else {
        _abort('unknown transfer message');
      }
    } catch (error) {
      _abort('malformed transfer message: $error');
    }
  }

  void _abort(String why) {
    _receiveTimeout?.cancel();
    _receiveTimeout = null;
    _buf = null;
    progress.value = null;
    status.value = 'Transfer aborted: $why';
  }

  Future<void> _finish() async {
    final buf = _buf, name = _name, expectedSize = _size, expectedHash = _hash;
    _buf = null;
    if (buf == null || name == null || _finishing) return;
    _finishing = true;
    try {
      final bytes = buf.takeBytes();
      if (bytes.length != expectedSize ||
          c.sha256.convert(bytes).toString() != expectedHash) {
        progress.value = null;
        status.value = 'Rejected $name: size/hash mismatch';
        return;
      }
      final dir = await receivedDir();
      if (_disposed) return;
      var file = File('${dir.path}/$name');
      for (var i = 1; await file.exists(); i++) {
        if (_disposed) return;
        file = File('${dir.path}/$i-$name');
      }
      if (_disposed) return;
      await file.writeAsBytes(bytes, flush: true);
      if (_disposed) return;
      progress.value = 1;
      status.value = 'Received $name (${bytes.length} bytes, hash OK)';
    } catch (error) {
      if (_disposed) return;
      progress.value = null;
      status.value = 'Could not save received file: $error';
    } finally {
      _finishing = false;
    }
  }

  void dispose() {
    _disposed = true;
    _receiveTimeout?.cancel();
    _receiveTimeout = null;
    _buf = null;
    status.dispose();
    progress.dispose();
  }
}
