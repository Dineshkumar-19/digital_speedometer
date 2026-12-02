import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class LiveRouteMapCard extends StatelessWidget {
  final List<LatLng> routePoints;
  final LatLng? currentPosition;
  final bool isTracking;
  final VoidCallback onClearRoute;

  const LiveRouteMapCard({
    super.key,
    required this.routePoints,
    required this.currentPosition,
    required this.isTracking,
    required this.onClearRoute,
  });

  // Dark mode color matrix for standard OpenStreetMap tiles
  static const ColorFilter _darkMapFilter = ColorFilter.matrix(<double>[
    -0.85,
    0.00,
    0.00,
    0.0,
    235,
    0.00,
    -0.85,
    0.00,
    0.0,
    240,
    0.00,
    0.00,
    -0.80,
    0.0,
    250,
    0.00,
    0.00,
    0.00,
    1.0,
    0,
  ]);

  @override
  Widget build(BuildContext context) {
    final LatLng center =
        currentPosition ??
        (routePoints.isNotEmpty
            ? routePoints.last
            : const LatLng(12.9121, 77.6446));

    return Container(
      height: 175,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF181B22),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isTracking
              ? const Color(0xFF00F0FF).withValues(alpha: 0.45)
              : Colors.white10,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: center,
              initialZoom: 16.0,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
              ),
            ),
            children: [
              // 100% Free OpenStreetMap Tiles with Dark Mode Filter (Zero API Key)
              ColorFiltered(
                colorFilter: _darkMapFilter,
                child: TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.dinesh.scooter_cluster',
                ),
              ),
              if (routePoints.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: routePoints,
                      strokeWidth: 4.5,
                      color: const Color(0xFF00F0FF),
                    ),
                  ],
                ),
              if (currentPosition != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: currentPosition!,
                      width: 26,
                      height: 26,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF00F0FF),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF00F0FF)
                                  .withValues(alpha: 0.7),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.navigation_rounded,
                          size: 14,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),

          // Top Overlay Pill
          Positioned(
            top: 8,
            left: 10,
            right: 10,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.route_rounded,
                        size: 13,
                        color: isTracking
                            ? const Color(0xFF00F0FF)
                            : Colors.white54,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        isTracking ? 'OSRM ROAD-SNAP LIVE' : 'ROUTE MAP',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ),
                if (routePoints.isNotEmpty)
                  InkWell(
                    onTap: onClearRoute,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: const Text(
                        'Clear',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
