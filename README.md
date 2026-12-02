# Scooter Digital Cluster

A custom Flutter digital cockpit and GPS telemetry dashboard built for scooters, bikes, and cars.

## Features
- **Live GPS Speedometer & Odometer:** Real-time speed gauge (`km/h`), persistent total odometer, Trip A / Trip B counters, and drive timer powered by `geolocator`.
- **Background Tracking & Notification:** Continuous GPS tracking even when minimized or swiped away using `flutter_foreground_task` and `wakelock_plus`.
- **Route Map:** Live interactive street map view via `flutter_map` and `latlong2`.
- **Fuel & Range Estimator:** Log fuel fills at the bunk to track average mileage (`km/l`) and estimated remaining range.
- **Maintenance Intervals:** Track service intervals such as Engine Oil changes against odometer distance.

## Tech Stack
- **Framework:** Flutter (Dart SDK ^3.13.4)
- **Packages:** `geolocator`, `flutter_foreground_task`, `flutter_map`, `latlong2`, `shared_preferences`, `wakelock_plus`, `sensors_plus`
- **Branding:** Custom launcher icon (`flutter_launcher_icons`) & native splash screen (`flutter_native_splash`)

## Build & Run
```bash
flutter pub get
flutter build apk --release --split-per-abi