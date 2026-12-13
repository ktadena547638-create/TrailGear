// Initializes Firebase, background messaging, and launches the TrailGear app.
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/env.dart';
import 'services/firebase_runtime.dart';
import 'services/notification_service.dart';
import 'screens/bootstrap_error_screen.dart';
import 'routing/app_router.dart';
import 'theme/app_theme.dart';

// Entry point that sets up system UI, Firebase, and error fallback before running the app.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ),
  );
  try {
    await FirebaseRuntime.initialize();
    // Skip background push handler on web or when running against local emulators.
    if (!kIsWeb && !Env.isLocalMode) {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    }
    runApp(const ProviderScope(child: TrailGearApp()));
  } catch (error) {
    // Shows a recovery screen if Firebase fails to start.
    runApp(
      MaterialApp(
        theme: buildAppTheme(),
        home: BootstrapErrorScreen(error: error),
      ),
    );
  }
}

// Root widget that wires up the app theme and GoRouter navigation.
class TrailGearApp extends ConsumerWidget {
  const TrailGearApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'TrailGear',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      routerConfig: ref.watch(appRouterProvider),
    );
  }
}
