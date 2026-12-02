import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(OdometerTaskHandler());
}

class GpsKalmanFilter {
  double? _lat;
  double? _lng;
  double _variance = -1.0;
  DateTime? _timestamp;

  final double _qMetersPerSecond = 1.5;

  void reset() {
    _variance = -1.0;
    _lat = null;
    _lng = null;
    _timestamp = null;
  }

  ({double lat, double lng}) process(
    double latMeasurement,
    double lngMeasurement,
    double accuracy,
    DateTime timestamp,
  ) {
    final double clampedAccuracy = math.max(accuracy, 4.0);

    if (_variance < 0) {
      _timestamp = timestamp;
      _lat = latMeasurement;
      _lng = lngMeasurement;
      _variance = clampedAccuracy * clampedAccuracy;
    } else {
      final double timeIncSec =
          timestamp.difference(_timestamp!).inMilliseconds / 1000.0;
      if (timeIncSec > 0) {
        _variance += timeIncSec * _qMetersPerSecond * _qMetersPerSecond;
        _timestamp = timestamp;
      }

      final double k =
          _variance / (_variance + (clampedAccuracy * clampedAccuracy));
      _lat = _lat! + k * (latMeasurement - _lat!);
      _lng = _lng! + k * (lngMeasurement - _lng!);
      _variance = (1.0 - k) * _variance;
    }

    return (lat: _lat!, lng: _lng!);
  }
}

class _TrackPoint {
  final double lat;
  final double lng;
  final int epochSec;
  final double accuracy;

  _TrackPoint(this.lat, this.lng, this.epochSec, this.accuracy);
}

class OdometerTaskHandler extends TaskHandler {
  StreamSubscription<Position>? _positionSub;
  StreamSubscription<UserAccelerometerEvent>? _accelSub;

  DateTime _lastOdoDiskSave = DateTime.fromMillisecondsSinceEpoch(0);

  static const MethodChannel _bubbleChannel = MethodChannel(
    'com.dinesh.scooter_cluster/bubble',
  );
  final GpsKalmanFilter _kalmanFilter = GpsKalmanFilter();
  double? _lastFilteredLat;
  double? _lastFilteredLng;
  DateTime? _lastFilteredTime;

  double _totalMeters = 0.0;
  DateTime _lastPhysicalMotionTime = DateTime.now();
  late SharedPreferences _prefs;

  // OSRM Road-Snapping Buffer
  final List<_TrackPoint> _osrmBatch = [];
  double _batchFallbackMeters = 0.0;
  bool _isSnapping = false;

  static const String totalMetersKey = 'total_scooter_meters';

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    _prefs = await SharedPreferences.getInstance();
    _totalMeters = _prefs.getDouble(totalMetersKey) ?? 0.0;

    _accelSub =
        userAccelerometerEventStream(
          samplingPeriod: const Duration(milliseconds: 200),
        ).listen((UserAccelerometerEvent event) {
          final double magnitude = math.sqrt(
            event.x * event.x + event.y * event.y + event.z * event.z,
          );
          if (magnitude > 0.75) {
            _lastPhysicalMotionTime = DateTime.now();
          }
        });

    final LocationSettings locationSettings = AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      intervalDuration: const Duration(seconds: 1),
      forceLocationManager: false,
    );

    _positionSub =
        Geolocator.getPositionStream(
          locationSettings: locationSettings,
        ).listen((Position rawPos) async {
          if (rawPos.accuracy > 12.0) return;

          final bool isPhysicallyMoving =
              DateTime.now().difference(_lastPhysicalMotionTime).inSeconds <= 2;
          final double dopplerSpeedMs = rawPos.speed > 0 ? rawPos.speed : 0.0;

          if (!isPhysicallyMoving || dopplerSpeedMs < 1.4) {
            if (_lastFilteredLat != null) {
              final anchored = _kalmanFilter.process(
                rawPos.latitude,
                rawPos.longitude,
                rawPos.accuracy,
                rawPos.timestamp,
              );
              _lastFilteredLat = anchored.lat;
              _lastFilteredLng = anchored.lng;
              _lastFilteredTime = rawPos.timestamp;
            }
            _broadcastUpdate(0.0, lat: rawPos.latitude, lng: rawPos.longitude);
            return;
          }

          final filtered = _kalmanFilter.process(
            rawPos.latitude,
            rawPos.longitude,
            rawPos.accuracy,
            rawPos.timestamp,
          );

          if (_lastFilteredLat == null || _lastFilteredTime == null) {
            _lastFilteredLat = filtered.lat;
            _lastFilteredLng = filtered.lng;
            _lastFilteredTime = rawPos.timestamp;
            _osrmBatch.add(
              _TrackPoint(
                filtered.lat,
                filtered.lng,
                rawPos.timestamp.millisecondsSinceEpoch ~/ 1000,
                rawPos.accuracy,
              ),
            );
            _broadcastUpdate(
              dopplerSpeedMs * 3.6,
              lat: filtered.lat,
              lng: filtered.lng,
            );
            return;
          }

          final double elapsedSec =
              rawPos.timestamp.difference(_lastFilteredTime!).inMilliseconds /
              1000.0;

          if (elapsedSec < 0.8) return;
          if (elapsedSec > 8.0) {
            _kalmanFilter.reset();
            _lastFilteredLat = filtered.lat;
            _lastFilteredLng = filtered.lng;
            _lastFilteredTime = rawPos.timestamp;
            _broadcastUpdate(
              dopplerSpeedMs * 3.6,
              lat: filtered.lat,
              lng: filtered.lng,
            );
            return;
          }

          final double deltaMeters = Geolocator.distanceBetween(
            _lastFilteredLat!,
            _lastFilteredLng!,
            filtered.lat,
            filtered.lng,
          );

          final double maxAllowedMeters = (dopplerSpeedMs * elapsedSec) + 3.5;
          final double distanceSpeedKmh = (deltaMeters / elapsedSec) * 3.6;
          final double dopplerSpeedKmh = dopplerSpeedMs * 3.6;
          final double finalSpeedKmh =
              (dopplerSpeedKmh * 0.85) + (distanceSpeedKmh * 0.15);

          if (deltaMeters >= 4.0 &&
              deltaMeters <= maxAllowedMeters &&
              finalSpeedKmh <= 115.0) {
            // Immediate live odometer update
            _totalMeters += deltaMeters;
            _batchFallbackMeters += deltaMeters;
            await _prefs.setDouble(totalMetersKey, _totalMeters);
            final now = DateTime.now();
            if (now.difference(_lastOdoDiskSave).inSeconds >= 5) {
              _lastOdoDiskSave = now;
              await _prefs.setDouble(totalMetersKey, _totalMeters);
            }

            _lastFilteredLat = filtered.lat;
            _lastFilteredLng = filtered.lng;
            _lastFilteredTime = rawPos.timestamp;

            _osrmBatch.add(
              _TrackPoint(
                filtered.lat,
                filtered.lng,
                rawPos.timestamp.millisecondsSinceEpoch ~/ 1000,
                rawPos.accuracy,
              ),
            );

            // Snap every 8 points onto real roads via free OSRM Match API
            if (_osrmBatch.length >= 8 && !_isSnapping) {
              _snapBatchToRoad();
            }

            _broadcastUpdate(
              finalSpeedKmh,
              lat: filtered.lat,
              lng: filtered.lng,
            );
          } else if (deltaMeters > maxAllowedMeters) {
            _kalmanFilter.reset();
            _lastFilteredLat = rawPos.latitude;
            _lastFilteredLng = rawPos.longitude;
            _lastFilteredTime = rawPos.timestamp;
            _broadcastUpdate(finalSpeedKmh);
          } else {
            _broadcastUpdate(finalSpeedKmh);
          }
        });
  }

  /// Snaps buffered GPS points onto OpenStreetMap roads and corrects distance
  Future<void> _snapBatchToRoad() async {
    if (_osrmBatch.length < 4) return;
    _isSnapping = true;

    final batchToProcess = List<_TrackPoint>.from(_osrmBatch);
    final double rawBatchDist = _batchFallbackMeters;

    // Keep last point as overlap anchor for next batch
    _osrmBatch
      ..clear()
      ..add(batchToProcess.last);
    _batchFallbackMeters = 0.0;

    try {
      final coords = batchToProcess.map((p) => '${p.lng},${p.lat}').join(';');
      final timestamps = batchToProcess.map((p) => '${p.epochSec}').join(';');
      final radiuses = batchToProcess
          .map((p) => p.accuracy.clamp(5.0, 15.0).toStringAsFixed(0))
          .join(';');

      final uri = Uri.parse(
        'https://router.project-osrm.org/match/v1/driving/$coords'
        '?timestamps=$timestamps&radiuses=$radiuses&geometries=geojson&overview=full',
      );

      final response = await http.get(uri).timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        if (json['code'] == 'Ok' && json['matchings'] != null) {
          final matchings = json['matchings'] as List;
          double snappedMeters = 0.0;
          List<List<double>> snappedPolyline = [];

          for (final m in matchings) {
            snappedMeters += (m['distance'] as num).toDouble();
            final geom = m['geometry'] as Map<String, dynamic>?;
            if (geom != null && geom['coordinates'] != null) {
              for (final c in (geom['coordinates'] as List)) {
                snappedPolyline.add([
                  (c[1] as num).toDouble(), // lat
                  (c[0] as num).toDouble(), // lng
                ]);
              }
            }
          }

          // Replace raw distance with true road-snapped distance if valid
          if (snappedMeters > 0 &&
              (snappedMeters - rawBatchDist).abs() < 250.0) {
            _totalMeters = (_totalMeters - rawBatchDist) + snappedMeters;
            await _prefs.setDouble(totalMetersKey, _totalMeters);

            FlutterForegroundTask.sendDataToMain({
              'totalMeters': _totalMeters,
              'snappedPoints': snappedPolyline,
            });
          }
        }
      }
    } catch (_) {
      // Offline or timeout — keeps accurate Kalman distance seamlessly
    } finally {
      _isSnapping = false;
    }
  }

  void _broadcastUpdate(double speedKmh, {double? lat, double? lng}) async {
    final double totalKm = _totalMeters / 1000.0;

    await _prefs.setDouble('live_speed_kmh', speedKmh);

    FlutterForegroundTask.updateService(
      notificationTitle: 'Speed: ${speedKmh.toStringAsFixed(0)} km/h',
      notificationText: 'Total Odometer: ${totalKm.toStringAsFixed(2)} km',
    );

    FlutterForegroundTask.sendDataToMain({
      'totalMeters': _totalMeters,
      'speedKmh': speedKmh,
      if (lat != null && lng != null) 'lat': lat,
      if (lat != null && lng != null) 'lng': lng,
    });
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _prefs.setDouble(totalMetersKey, _totalMeters);
    await _prefs.setDouble('live_speed_kmh', 0.0);
    try {
      await _bubbleChannel.invokeMethod('hideBubble');
    } catch (_) {}

    FlutterForegroundTask.sendDataToMain({
      'totalMeters': _totalMeters,
      'speedKmh': 0.0,
    });
    await _accelSub?.cancel();
    await _positionSub?.cancel();
  }
}
