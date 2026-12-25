import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../live_location.dart';

/// OpenStreetMap tiles centred on [location].
class LiveLocationMap extends StatelessWidget {
  const LiveLocationMap({super.key, required this.location});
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
    const gridTiles = 7;
    final gridSize = tileSize * gridTiles;
    final centerTileOffset = tileSize * 3;
    final locationX = centerTileOffset + px, locationY = centerTileOffset + py;
    return SizedBox(
      height: 250,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: LayoutBuilder(builder: (context, constraints) {
          final dx = constraints.maxWidth / 2 - locationX;
          final dy = constraints.maxHeight / 2 - locationY;
          return Stack(children: [
            Positioned.fill(child: ColoredBox(color: Colors.black12)),
            Transform.translate(
              offset: Offset(dx, dy),
              child: SizedBox(
                width: gridSize,
                height: gridSize,
                child: Stack(children: [
                  for (var x = -3; x <= 3; x++)
                    for (var y = -3; y <= 3; y++)
                      Positioned(
                        left: (x + 3) * tileSize,
                        top: (y + 3) * tileSize,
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
