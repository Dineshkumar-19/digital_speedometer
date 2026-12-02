import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens/dashboard_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();

  // Lock portrait & dark status bar for instant cluster presentation
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Color(0xFF181B22),
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF101216),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // Preload SharedPreferences before first frame so dashboard renders with zero flicker
  final prefs = await SharedPreferences.getInstance();

  runApp(ScooterClusterApp(prefs: prefs));
}

class ScooterClusterApp extends StatelessWidget {
  final SharedPreferences prefs;

  const ScooterClusterApp({super.key, required this.prefs});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Scooter Digital Cluster',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF101216),
      ),
      home: WithForegroundTask(child: ScooterDashboardScreen(prefs: prefs)),
    );
  }
}
