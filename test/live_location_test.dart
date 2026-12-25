import 'package:flutter_test/flutter_test.dart';
import 'package:rdesk_app/live_location.dart';

void main() {
  test('location message round trips', () {
    final fix = LiveLocation(
        latitude: 23.8103,
        longitude: 90.4125,
        accuracy: 8.5,
        timestamp: DateTime.now().millisecondsSinceEpoch);
    expect(LiveLocation.fromJson(fix.toMessage())?.latitude, 23.8103);
    expect(LiveLocation.fromJson(fix.toMessage())?.longitude, 90.4125);
  });

  test('invalid location messages are rejected', () {
    final now = DateTime.now().millisecondsSinceEpoch;
    expect(
        LiveLocation.fromJson({
          'k': 'location',
          'lat': 91,
          'lon': 0,
          'accuracy': 1,
          'timestamp': now
        }),
        isNull);
    expect(
        LiveLocation.fromJson({
          'k': 'location',
          'lat': 0,
          'lon': 181,
          'accuracy': 1,
          'timestamp': now
        }),
        isNull);
    expect(
        LiveLocation.fromJson({
          'k': 'location',
          'lat': 0,
          'lon': 0,
          'accuracy': -1,
          'timestamp': now
        }),
        isNull);
    expect(
        LiveLocation.fromJson({
          'k': 'location',
          'lat': 0,
          'lon': 0,
          'accuracy': 1,
          'timestamp': 'now'
        }),
        isNull);
    expect(
        LiveLocation.fromJson({
          'k': 'location',
          'lat': 0,
          'lon': 0,
          'accuracy': 1,
          'timestamp': now - 180000
        }),
        isNull);
    expect(
        LiveLocation.fromJson({
          'k': 'not-location',
          'lat': 0,
          'lon': 0,
          'accuracy': 1,
          'timestamp': now
        }),
        isNull);
  });
}
