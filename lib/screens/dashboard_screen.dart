import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/service_part.dart';
import '../services/odometer_task_handler.dart';
import '../widgets/live_route_map.dart';
import '../widgets/scooter_gauge.dart';

class ScooterDashboardScreen extends StatefulWidget {
  final SharedPreferences prefs;

  const ScooterDashboardScreen({super.key, required this.prefs});

  @override
  State<ScooterDashboardScreen> createState() => _ScooterDashboardScreenState();
}

class _ScooterDashboardScreenState extends State<ScooterDashboardScreen>
    with WidgetsBindingObserver {
  late final SharedPreferences _prefs;

  // Fine-grained ValueNotifiers prevent full-screen rebuilds every second
  late final ValueNotifier<double> _totalMetersNotifier;
  late final ValueNotifier<double> _speedNotifier;
  late final ValueNotifier<int> _tickNotifier;

  double _tripABaseKm = 0.0;
  double _tripBBaseKm = 0.0;
  bool _isTracking = false;
  bool _showMap = false;

  static const MethodChannel _bubbleChannel = MethodChannel(
    'com.dinesh.scooter_cluster/bubble',
  );

  final List<LatLng> _routePoints = [];
  LatLng? _currentLatLng;

  // Drive Time State
  Timer? _driveTimer;
  int _savedRideSeconds = 0;
  DateTime? _rideStartTime;
  static const String _savedRideSecKey = 'saved_ride_seconds';
  static const String _rideStartEpochKey = 'ride_start_epoch_ms';

  // Fuel & Mileage State
  double? _lastFuelOdoKm;
  double _lastFuelLitres = 0.0;
  double _avgMileageKml = 0.0;

  static const String _tripAKey = 'trip_a_base_km';
  static const String _tripBKey = 'trip_b_base_km';
  static const String _lastFuelOdoKey = 'last_fuel_odo_km';
  static const String _lastFuelLitresKey = 'last_fuel_litres';
  static const String _avgMileageKey = 'avg_mileage_kml';

  final List<ServicePart> _parts = [
    ServicePart(
      id: 'engine_oil',
      name: 'Engine Oil',
      intervalKm: 2500.0,
      icon: Icons.oil_barrel_rounded,
    ),
    ServicePart(
      id: 'air_filter',
      name: 'Air Filter',
      intervalKm: 8000.0,
      icon: Icons.air_rounded,
    ),
    ServicePart(
      id: 'brake_pads',
      name: 'Brake Pads / Shoes',
      intervalKm: 10000.0,
      icon: Icons.disc_full_rounded,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _prefs = widget.prefs;

    // Synchronous initialization from preloaded SharedPreferences (0ms startup wait)
    _totalMetersNotifier = ValueNotifier<double>(
      _prefs.getDouble(OdometerTaskHandler.totalMetersKey) ?? 0.0,
    );
    _speedNotifier = ValueNotifier<double>(0.0);
    _tickNotifier = ValueNotifier<int>(0);

    _readPrefsSync();

    WidgetsBinding.instance.addObserver(this);
    _initForegroundTask();
    FlutterForegroundTask.addTaskDataCallback(_onReceiveTaskData);

    // Defer service check & map tile loading until after first frame paints
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkServiceStatus();
      Future.delayed(const Duration(milliseconds: 180), () {
        if (mounted) setState(() => _showMap = true);
      });
    });
  }

  void _readPrefsSync() {
    _tripABaseKm = _prefs.getDouble(_tripAKey) ?? 0.0;
    _tripBBaseKm = _prefs.getDouble(_tripBKey) ?? 0.0;
    _lastFuelOdoKm = _prefs.getDouble(_lastFuelOdoKey);
    _lastFuelLitres = _prefs.getDouble(_lastFuelLitresKey) ?? 0.0;
    _avgMileageKml = _prefs.getDouble(_avgMileageKey) ?? 0.0;

    _savedRideSeconds = _prefs.getInt(_savedRideSecKey) ?? 0;
    final int? startEpoch = _prefs.getInt(_rideStartEpochKey);
    _rideStartTime = startEpoch != null
        ? DateTime.fromMillisecondsSinceEpoch(startEpoch)
        : null;

    for (final part in _parts) {
      part.lastResetKm = _prefs.getDouble('reset_km_${part.id}') ?? 0.0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _driveTimer?.cancel();
    _totalMetersNotifier.dispose();
    _speedNotifier.dispose();
    _tickNotifier.dispose();
    WakelockPlus.disable();
    FlutterForegroundTask.removeTaskDataCallback(_onReceiveTaskData);
    super.dispose();
  }

  Future<void> _launchSpeedBubble() async {
    final bool hasPerm =
        await _bubbleChannel.invokeMethod<bool>('hasPermission') ?? false;
    if (!hasPerm) {
      await _bubbleChannel.invokeMethod('requestPermission');
      return;
    }
    await _bubbleChannel.invokeMethod('showBubble', {
      'speed': _speedNotifier.value,
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.paused && _isTracking) {
      await _launchSpeedBubble();
    } else if (state == AppLifecycleState.resumed) {
      await _bubbleChannel.invokeMethod('hideBubble');
    }
  }

  void _onReceiveTaskData(Object data) {
    if (data is Map<String, dynamic>) {
      if (data.containsKey('totalMeters')) {
        _totalMetersNotifier.value = (data['totalMeters'] as num).toDouble();
      }
      if (data.containsKey('speedKmh')) {
        final double spd = (data['speedKmh'] as num).toDouble();
        _speedNotifier.value = spd;
        _bubbleChannel.invokeMethod('updateSpeed', {'speed': spd});
      }

      bool mapNeedsRebuild = false;
      if (data.containsKey('lat') && data.containsKey('lng')) {
        final pt = LatLng(
          (data['lat'] as num).toDouble(),
          (data['lng'] as num).toDouble(),
        );
        _currentLatLng = pt;
        _routePoints.add(pt);
        mapNeedsRebuild = true;
      }
      if (data.containsKey('snappedPoints')) {
        final snapped = (data['snappedPoints'] as List)
            .map(
              (c) => LatLng((c[0] as num).toDouble(), (c[1] as num).toDouble()),
            )
            .toList();
        if (snapped.isNotEmpty) {
          _routePoints.addAll(snapped);
          mapNeedsRebuild = true;
        }
      }

      if (mapNeedsRebuild && mounted) {
        setState(() {});
      }
    }
  }

  void _initForegroundTask() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'scooter_odometer_channel',
        channelName: 'Scooter GPS Tracking',
        channelDescription: 'Tracks live speed and scooter distance.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: false,
      ),
    );
  }

  Future<void> _reloadFromDisk() async {
    await _prefs.reload();
    _totalMetersNotifier.value =
        _prefs.getDouble(OdometerTaskHandler.totalMetersKey) ?? 0.0;
    setState(() {
      _readPrefsSync();
    });
  }

  Future<void> _checkServiceStatus() async {
    final running = await FlutterForegroundTask.isRunningService;
    if (running) {
      await WakelockPlus.enable();
      _startUiTimer();
    }
    if (mounted) {
      setState(() => _isTracking = running);
    }
  }

  void _startUiTimer() {
    _driveTimer?.cancel();
    _driveTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        // Updates ONLY the gauge drive time without rebuilding map/cards
        _tickNotifier.value++;
      }
    });
  }

  Future<bool> _handlePermissions() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      _showSnack('Enable GPS / Location services first.');
      return false;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _showSnack('Location permission is required.');
        return false;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      _showSnack('Enable location permission in App Settings.');
      await Geolocator.openAppSettings();
      return false;
    }

    final notifStatus =
        await FlutterForegroundTask.checkNotificationPermission();
    if (notifStatus != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }

    return true;
  }

  Future<void> _toggleTracking() async {
    if (_isTracking) {
      await _bubbleChannel.invokeMethod('hideBubble');
      await FlutterForegroundTask.stopService();
      await WakelockPlus.disable();
      _driveTimer?.cancel();

      if (_rideStartTime != null) {
        _savedRideSeconds += DateTime.now()
            .difference(_rideStartTime!)
            .inSeconds;
        _rideStartTime = null;
        await _prefs.setInt(_savedRideSecKey, _savedRideSeconds);
        await _prefs.remove(_rideStartEpochKey);
      }

      _speedNotifier.value = 0.0;
      setState(() => _isTracking = false);
      await _reloadFromDisk();
    } else {
      if (!await _handlePermissions()) return;

      _rideStartTime = DateTime.now();
      await _prefs.setInt(
        _rideStartEpochKey,
        _rideStartTime!.millisecondsSinceEpoch,
      );

      await FlutterForegroundTask.startService(
        serviceId: 101,
        notificationTitle: 'Speed: 0 km/h',
        notificationText:
            'Total Odometer: ${(_totalMetersNotifier.value / 1000).toStringAsFixed(2)} km',
        callback: startCallback,
      );
      await WakelockPlus.enable();
      _startUiTimer();
      setState(() => _isTracking = true);
      await _launchSpeedBubble();
    }
  }

  Future<void> _showEditMileageDialog() async {
    final controller = TextEditingController(
      text: (_avgMileageKml > 0 ? _avgMileageKml : 45.0).toStringAsFixed(1),
    );
    final double? val = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text(
          'Set Avg Mileage (km/l)',
          style: TextStyle(color: Colors.white),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'e.g. 45.0',
            suffixText: 'km/l',
            suffixStyle: TextStyle(color: Colors.amberAccent),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await _prefs.remove(_avgMileageKey);
              await _prefs.remove(_lastFuelOdoKey);
              await _prefs.remove(_lastFuelLitresKey);
              setState(() {
                _avgMileageKml = 0.0;
                _lastFuelOdoKm = null;
                _lastFuelLitres = 0.0;
              });
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text(
              'Reset Fuel',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              final v = double.tryParse(controller.text.trim());
              if (v != null && v > 0) Navigator.pop(ctx, v);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (val != null) {
      await _prefs.setDouble(_avgMileageKey, val);
      setState(() => _avgMileageKml = val);
    }
  }

  Future<void> _showLogFuelDialog() async {
    final litresController = TextEditingController();
    final double currentTotalKm = _totalMetersNotifier.value / 1000.0;

    final double? litres = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Row(
          children: [
            Icon(Icons.local_gas_station_rounded, color: Colors.amberAccent),
            SizedBox(width: 8),
            Text('Log Petrol Fill-Up', style: TextStyle(color: Colors.white)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Current ODO: ${currentTotalKm.toStringAsFixed(1)} km',
              style: const TextStyle(color: Colors.white60, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: litresController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: const TextStyle(color: Colors.white, fontSize: 18),
              decoration: const InputDecoration(
                labelText: 'Petrol Filled (Litres)',
                labelStyle: TextStyle(color: Colors.white54),
                hintText: 'e.g. 3.5',
                hintStyle: TextStyle(color: Colors.white24),
                suffixText: 'L',
                suffixStyle: TextStyle(
                  color: Colors.amberAccent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.amberAccent,
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              final val = double.tryParse(litresController.text.trim());
              if (val != null && val > 0) Navigator.pop(ctx, val);
            },
            child: const Text('Save Fill-Up'),
          ),
        ],
      ),
    );

    if (litres != null) {
      double updatedMileage = _avgMileageKml;

      if (_lastFuelOdoKm != null &&
          _lastFuelLitres > 0 &&
          (currentTotalKm - _lastFuelOdoKm!) >= 15.0) {
        final double distanceCovered = currentTotalKm - _lastFuelOdoKm!;
        final double tripMileage = (distanceCovered / _lastFuelLitres).clamp(
          20.0,
          75.0,
        );

        updatedMileage = _avgMileageKml > 0
            ? (_avgMileageKml * 0.4) + (tripMileage * 0.6)
            : tripMileage;
      }

      final double prevEffectiveMileage = _avgMileageKml > 0
          ? _avgMileageKml
          : 45.0;
      final double prevDrivenKm = _lastFuelOdoKm != null
          ? (currentTotalKm - _lastFuelOdoKm!).clamp(0.0, double.infinity)
          : 0.0;
      final double unusedLitres =
          (_lastFuelLitres - (prevDrivenKm / prevEffectiveMileage)).clamp(
            0.0,
            5.5,
          );
      final double totalTankLitres = (unusedLitres + litres).clamp(0.0, 5.5);

      await _prefs.setDouble(_lastFuelOdoKey, currentTotalKm);
      await _prefs.setDouble(_lastFuelLitresKey, totalTankLitres);
      await _prefs.setDouble(_avgMileageKey, updatedMileage);

      setState(() {
        _lastFuelOdoKm = currentTotalKm;
        _lastFuelLitres = totalTankLitres;
        _avgMileageKml = updatedMileage;
      });

      final msg = updatedMileage > 0
          ? 'Logged ${litres.toStringAsFixed(2)} L (Tank: ${totalTankLitres.toStringAsFixed(2)} L) • Avg: ${updatedMileage.toStringAsFixed(1)} km/l'
          : 'Logged ${litres.toStringAsFixed(2)} L (Tank: ${totalTankLitres.toStringAsFixed(2)} L)!';
      _showSnack(msg);
    }
  }

  Future<void> _resetTrip(String tripName, String prefKey) async {
    final double currentTotalKm = _totalMetersNotifier.value / 1000.0;
    await _prefs.setDouble(prefKey, currentTotalKm);

    DateTime? updatedStartTime = _rideStartTime;
    if (prefKey == _tripAKey) {
      await _prefs.setInt(_savedRideSecKey, 0);
      if (_isTracking) {
        updatedStartTime = DateTime.now();
        await _prefs.setInt(
          _rideStartEpochKey,
          updatedStartTime.millisecondsSinceEpoch,
        );
      }
    }

    setState(() {
      if (prefKey == _tripAKey) {
        _tripABaseKm = currentTotalKm;
        _savedRideSeconds = 0;
        _rideStartTime = updatedStartTime;
      } else {
        _tripBBaseKm = currentTotalKm;
      }
    });

    _showSnack(
      prefKey == _tripAKey
          ? 'Trip A & Drive Time reset'
          : '$tripName reset to 0.0 km',
    );
  }

  Future<void> _editTotalOdometer() async {
    if (_isTracking) {
      _showSnack('Stop the ride before editing odometer.');
      return;
    }
    final controller = TextEditingController(
      text: (_totalMetersNotifier.value / 1000.0).toStringAsFixed(1),
    );
    final double? newKm = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text(
          'Set Total Odometer (km)',
          style: TextStyle(color: Colors.white),
        ),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Enter kilometers',
            hintStyle: TextStyle(color: Colors.white38),
            suffixText: 'km',
            suffixStyle: TextStyle(color: Colors.cyanAccent),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final val = double.tryParse(controller.text.trim());
              if (val != null && val >= 0) Navigator.pop(ctx, val);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (newKm != null) {
      final meters = newKm * 1000.0;
      await _prefs.setDouble(OdometerTaskHandler.totalMetersKey, meters);
      _totalMetersNotifier.value = meters;
      setState(() {});
      _showSnack('Total odometer updated to ${newKm.toStringAsFixed(1)} km');
    }
  }

  Future<void> _resetPartInterval(ServicePart part) async {
    final double currentTotalKm = _totalMetersNotifier.value / 1000.0;
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text(
          'Reset ${part.name}?',
          style: const TextStyle(color: Colors.white),
        ),
        content: Text(
          'Mark ${part.name} as serviced at ${currentTotalKm.toStringAsFixed(1)} km?',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _prefs.setDouble('reset_km_${part.id}', currentTotalKm);
      setState(() => part.lastResetKm = currentTotalKm);
      _showSnack('${part.name} tracker reset!');
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF101216),
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SCOOTER DIGITAL CLUSTER',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
            Text(
              'CUSTOM EDITION • DK',
              style: TextStyle(
                fontSize: 10,
                color: Color(0xFF00F0FF),
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF181B22),
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: TextButton.icon(
              onPressed: _showLogFuelDialog,
              icon: const Icon(
                Icons.local_gas_station_rounded,
                color: Colors.amberAccent,
                size: 20,
              ),
              label: const Text(
                'Log Fuel',
                style: TextStyle(
                  color: Colors.amberAccent,
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: TextButton.styleFrom(
                backgroundColor: Colors.amberAccent.withValues(alpha: 0.12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Isolated rebuilds for Speedometer + ODO + Drive Time
              AnimatedBuilder(
                animation: Listenable.merge([
                  _speedNotifier,
                  _totalMetersNotifier,
                  _tickNotifier,
                ]),
                builder: (context, _) {
                  final double totalKm = _totalMetersNotifier.value / 1000.0;
                  final double tripAKm = (totalKm - _tripABaseKm).clamp(
                    0.0,
                    double.infinity,
                  );
                  final double tripBKm = (totalKm - _tripBBaseKm).clamp(
                    0.0,
                    double.infinity,
                  );
                  final oilPart = _parts.first;
                  final bool isOilDue =
                      (totalKm - oilPart.lastResetKm) >=
                      (oilPart.intervalKm * 0.85);

                  final int activeSeconds =
                      (_isTracking && _rideStartTime != null)
                      ? DateTime.now().difference(_rideStartTime!).inSeconds
                      : 0;
                  final Duration totalRideDuration = Duration(
                    seconds: _savedRideSeconds + activeSeconds,
                  );

                  return ScooterSpeedometerGauge(
                    speedKmh: _speedNotifier.value,
                    totalKm: totalKm,
                    tripAKm: tripAKm,
                    tripBKm: tripBKm,
                    rideDuration: totalRideDuration,
                    isTracking: _isTracking,
                    isOilDue: isOilDue,
                    onEditOdometer: _editTotalOdometer,
                    onResetTripA: () => _resetTrip('Trip A', _tripAKey),
                    onResetTripB: () => _resetTrip('Trip B', _tripBKey),
                  );
                },
              ),

              const SizedBox(height: 12),

              // Deferred map mount prevents startup frame drop
              if (_showMap)
                LiveRouteMapCard(
                  routePoints: _routePoints,
                  currentPosition: _currentLatLng,
                  isTracking: _isTracking,
                  onClearRoute: () => setState(() => _routePoints.clear()),
                )
              else
                Container(
                  height: 165,
                  decoration: BoxDecoration(
                    color: const Color(0xFF181B22),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white10),
                  ),
                ),

              const SizedBox(height: 12),

              // Fuel & Maintenance rebuild only when totalMeters changes
              ValueListenableBuilder<double>(
                valueListenable: _totalMetersNotifier,
                builder: (context, totalMeters, _) {
                  final double totalKm = totalMeters / 1000.0;
                  final double effectiveMileage = _avgMileageKml > 0
                      ? _avgMileageKml
                      : 45.0;
                  final double kmSinceRefuel = _lastFuelOdoKm != null
                      ? (totalKm - _lastFuelOdoKm!).clamp(0.0, double.infinity)
                      : 0.0;
                  final double estTotalRange =
                      _lastFuelLitres * effectiveMileage;
                  final double estRemainingKm = (estTotalRange - kmSinceRefuel)
                      .clamp(0.0, double.infinity);
                  final bool isLowFuel =
                      _lastFuelLitres > 0 && estRemainingKm <= 35.0;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Fuel & Mileage Badge Strip
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF181B22),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isLowFuel
                                ? Colors.redAccent.withValues(alpha: 0.7)
                                : Colors.white10,
                          ),
                        ),
                        child: GestureDetector(
                          onTap: _showEditMileageDialog,
                          behavior: HitTestBehavior.opaque,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.local_gas_station_rounded,
                                    color: isLowFuel
                                        ? Colors.redAccent
                                        : Colors.amberAccent,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Row(
                                        children: [
                                          Text(
                                            'AVG MILEAGE',
                                            style: TextStyle(
                                              color: Colors.white38,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              letterSpacing: 0.8,
                                            ),
                                          ),
                                          SizedBox(width: 4),
                                          Icon(
                                            Icons.edit_rounded,
                                            color: Colors.white38,
                                            size: 11,
                                          ),
                                        ],
                                      ),
                                      Text(
                                        _avgMileageKml > 0
                                            ? '${_avgMileageKml.toStringAsFixed(1)} km/l'
                                            : '--.- km/l',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    isLowFuel
                                        ? 'LOW FUEL • RESERVE'
                                        : 'EST. RANGE LEFT',
                                    style: TextStyle(
                                      color: isLowFuel
                                          ? Colors.redAccent
                                          : Colors.white38,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                  Text(
                                    _lastFuelLitres > 0
                                        ? '~${estRemainingKm.toStringAsFixed(0)} km (${kmSinceRefuel.toStringAsFixed(0)} km driven)'
                                        : 'Tap Log Fuel at bunk',
                                    style: TextStyle(
                                      color: isLowFuel
                                          ? Colors.redAccent
                                          : Colors.amberAccent,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),
                      const Text(
                        'MAINTENANCE INTERVALS',
                        style: TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 8),

                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _parts.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final part = _parts[index];
                          final double drivenSinceReset =
                              (totalKm - part.lastResetKm).clamp(
                                0.0,
                                double.infinity,
                              );
                          final double progress =
                              (drivenSinceReset / part.intervalKm).clamp(
                                0.0,
                                1.0,
                              );
                          final bool isDueSoon = progress >= 0.85;

                          return Container(
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: const Color(0xFF181B22),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isDueSoon
                                    ? Colors.orangeAccent.withValues(alpha: 0.6)
                                    : Colors.white10,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      part.icon,
                                      color: isDueSoon
                                          ? Colors.orangeAccent
                                          : Colors.cyanAccent,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        part.name,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${drivenSinceReset.toStringAsFixed(0)} / ${part.intervalKm.toInt()} km',
                                      style: TextStyle(
                                        color: isDueSoon
                                            ? Colors.orangeAccent
                                            : Colors.white70,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    InkWell(
                                      onTap: () => _resetPartInterval(part),
                                      borderRadius: BorderRadius.circular(8),
                                      child: const Padding(
                                        padding: EdgeInsets.all(4.0),
                                        child: Icon(
                                          Icons.restart_alt_rounded,
                                          color: Colors.white54,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: progress,
                                    minHeight: 7,
                                    backgroundColor: Colors.white10,
                                    color: isDueSoon
                                        ? Colors.orangeAccent
                                        : Colors.greenAccent,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _toggleTracking,
              icon: Icon(
                _isTracking ? Icons.stop_circle : Icons.play_arrow_rounded,
                size: 26,
              ),
              label: Text(
                _isTracking ? 'STOP RIDE' : 'START RIDE',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _isTracking
                    ? Colors.redAccent
                    : Colors.greenAccent[400],
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
