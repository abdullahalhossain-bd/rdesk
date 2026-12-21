import 'dart:convert';
import 'package:crypto/crypto.dart';

class AuditEvent {
  const AuditEvent({
    required this.id,
    required this.timestamp,
    required this.type,
    required this.outcome,
    required this.detail,
    this.deviceId,
    this.sessionId,
    this.previousHash = '',
    this.hash = '',
  });

  final String id;
  final int timestamp;
  final String type;
  final String outcome;
  final String detail;
  final String? deviceId;
  final String? sessionId;
  final String previousHash;
  final String hash;

  Map<String, dynamic> payload() => {
        'id': id,
        'timestamp': timestamp,
        'type': type,
        'outcome': outcome,
        'detail': detail,
        'deviceId': deviceId,
        'sessionId': sessionId,
        'previousHash': previousHash,
      };

  String calculateHash() =>
      sha256.convert(utf8.encode(jsonEncode(payload()))).toString();

  AuditEvent sealed(String previous) {
    final unsigned = AuditEvent(
      id: id,
      timestamp: timestamp,
      type: type,
      outcome: outcome,
      detail: detail,
      deviceId: deviceId,
      sessionId: sessionId,
      previousHash: previous,
    );
    return AuditEvent(
      id: unsigned.id,
      timestamp: unsigned.timestamp,
      type: unsigned.type,
      outcome: unsigned.outcome,
      detail: unsigned.detail,
      deviceId: unsigned.deviceId,
      sessionId: unsigned.sessionId,
      previousHash: previous,
      hash: unsigned.calculateHash(),
    );
  }

  Map<String, dynamic> toJson() => {...payload(), 'hash': hash};

  factory AuditEvent.fromJson(Map<String, dynamic> json) => AuditEvent(
        id: json['id'] as String,
        timestamp: json['timestamp'] as int,
        type: json['type'] as String,
        outcome: json['outcome'] as String,
        detail: json['detail'] as String,
        deviceId: json['deviceId'] as String?,
        sessionId: json['sessionId'] as String?,
        previousHash: json['previousHash'] as String? ?? '',
        hash: json['hash'] as String? ?? '',
      );

  factory AuditEvent.legacy(String value, int index) => AuditEvent(
        id: 'legacy-$index',
        timestamp:
            DateTime.tryParse(value.length >= 19 ? value.substring(0, 19) : '')
                    ?.millisecondsSinceEpoch ??
                DateTime.now().millisecondsSinceEpoch,
        type: 'legacy',
        outcome: 'info',
        detail: value,
      );

  static bool verify(List<AuditEvent> events, {String anchor = ''}) {
    var previous = anchor;
    for (final event in events.reversed) {
      if (event.previousHash != previous || event.hash != event.calculateHash())
        return false;
      previous = event.hash;
    }
    return true;
  }

  static List<AuditEvent> sealNewestFirst(List<AuditEvent> newestFirst,
      {String anchor = ''}) {
    var previous = anchor;
    final oldestFirst = newestFirst.reversed.toList();
    final sealedOldest = <AuditEvent>[];
    for (final event in oldestFirst) {
      final sealed = event.sealed(previous);
      sealedOldest.add(sealed);
      previous = sealed.hash;
    }
    return sealedOldest.reversed.toList();
  }
}
