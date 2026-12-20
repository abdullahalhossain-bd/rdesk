class LiveLocation {
  const LiveLocation(
      {required this.latitude,
      required this.longitude,
      required this.accuracy,
      required this.timestamp,
      this.lastKnown = false});
  final double latitude, longitude, accuracy;
  final int timestamp;
  final bool lastKnown;

  Map<String, dynamic> toMessage() => {
        'k': 'location',
        'lat': latitude,
        'lon': longitude,
        'accuracy': accuracy,
        'timestamp': timestamp,
        'lastKnown': lastKnown,
      };

  static LiveLocation? fromJson(Map<String, dynamic> value) {
    if (value['k'] != 'location') return null;
    final lat = value['lat'], lon = value['lon'];
    final accuracy = value['accuracy'], timestamp = value['timestamp'];
    if (lat is! num || lon is! num || accuracy is! num || timestamp is! int)
      return null;
    final latitude = lat.toDouble(),
        longitude = lon.toDouble(),
        metres = accuracy.toDouble();
    final lastKnown = value['lastKnown'] == true;
    if (!latitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        !longitude.isFinite ||
        longitude < -180 ||
        longitude > 180 ||
        !metres.isFinite ||
        metres < 0 ||
        metres > 100000 ||
        (!lastKnown &&
            timestamp <= DateTime.now().millisecondsSinceEpoch - 120000) ||
        timestamp > DateTime.now().millisecondsSinceEpoch + 300000) return null;
    return LiveLocation(
        latitude: latitude,
        longitude: longitude,
        accuracy: metres,
        timestamp: timestamp,
        lastKnown: lastKnown);
  }
}
