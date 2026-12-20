import 'package:flutter_test/flutter_test.dart';
import 'package:rdesk_app/security_audit.dart';

void main() {
  AuditEvent event(String id) => AuditEvent(
        id: id,
        timestamp: int.parse(id),
        type: 'permission',
        outcome: 'warning',
        detail: 'test event $id',
      );

  test('audit chain remains verifiable after oldest event rollover', () {
    final sealed = AuditEvent.sealNewestFirst([
      event('3'),
      event('2'),
      event('1'),
    ]);
    final evictedOldest = sealed.last;
    final retained = sealed.take(2).toList();

    expect(AuditEvent.verify(sealed), isTrue);
    expect(AuditEvent.verify(retained), isFalse);
    expect(
      AuditEvent.verify(retained, anchor: evictedOldest.hash),
      isTrue,
    );
  });

  test('tampered retained event fails anchored verification', () {
    const anchor = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final anchored = AuditEvent.sealNewestFirst([
      event('2'),
      event('1'),
    ], anchor: anchor);
    expect(AuditEvent.verify(anchored, anchor: anchor), isTrue);

    final newest = anchored.first;
    final tampered = AuditEvent(
      id: newest.id,
      timestamp: newest.timestamp,
      type: newest.type,
      outcome: newest.outcome,
      detail: 'changed',
      deviceId: newest.deviceId,
      sessionId: newest.sessionId,
      previousHash: newest.previousHash,
      hash: newest.hash,
    );
    expect(
      AuditEvent.verify([tampered, ...anchored.skip(1)], anchor: anchor),
      isFalse,
    );
  });
}
