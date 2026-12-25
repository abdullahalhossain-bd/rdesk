import 'package:flutter_test/flutter_test.dart';
import 'package:rdesk_app/rtc_session.dart';

void main() {
  test('uses a STUN fallback when no TURN credentials are configured', () {
    final servers = rtcConfig(null)['iceServers'] as List;

    expect(servers, hasLength(1));
    expect(
      servers.first,
      {
        'urls': ['stun:stun.l.google.com:19302']
      },
    );
  });

  test('adds TURN only when URLs and both credentials are valid', () {
    final servers = rtcConfig({
      'urls': ['turn:turn.example.com:3478?transport=udp'],
      'username': 'temporary-user',
      'credential': 'temporary-password',
    })['iceServers'] as List;

    expect(servers, hasLength(2));
    expect(servers[1], {
      'urls': ['turn:turn.example.com:3478?transport=udp'],
      'username': 'temporary-user',
      'credential': 'temporary-password',
    });
  });

  test('ignores incomplete TURN configuration without losing STUN', () {
    final servers = rtcConfig({
      'urls': ['turn:turn.example.com:3478'],
      'username': 'temporary-user',
    })['iceServers'] as List;

    expect(servers, hasLength(1));
    expect(servers.first, {
      'urls': ['stun:stun.l.google.com:19302'],
    });
  });
}
