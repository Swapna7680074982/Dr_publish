import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'screens/splash_screen.dart';
import 'state/app_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DrPublishApp(controller: AppController()));
}

class DrPublishApp extends StatelessWidget {
  const DrPublishApp({
    super.key,
    required this.controller,
    this.splashDelay = const Duration(milliseconds: 1400),
  });

  final AppController controller;
  final Duration splashDelay;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dr_publish',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: SplashScreen(
        controller: controller,
        splashDelay: splashDelay,
      ),
    );
  }
}
