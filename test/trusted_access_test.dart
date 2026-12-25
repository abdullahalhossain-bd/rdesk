import 'package:flutter_test/flutter_test.dart';
import 'package:rdesk_app/protocol.dart';

void main() {
  test('unattended capability checks reject any scope expansion', () {
    expect(
        isCapabilitySubset(['view', 'control'], ['view', 'control', 'files']),
        isTrue);
    expect(isCapabilitySubset(['view', 'files'], ['view', 'control']), isFalse);
  });

  test('trust grant signature message sorts capabilities deterministically',
      () {
    final a = trustGrantMessage('123456789', 'hostPub', '987654321', 'peerPub',
        ['control', 'view', 'camera']);
    final b = trustGrantMessage('123456789', 'hostPub', '987654321', 'peerPub',
        ['camera', 'view', 'control']);
    expect(a, b);
    expect(a, contains('camera,control,view'));
  });

  test('trust revocation message binds both device identities', () {
    expect(
      trustRevokeMessage('123456789', 'hostPub', '987654321', 'peerPub'),
      'rd-trust-v1|revoke|123456789|hostPub|987654321|peerPub',
    );
  });
}
