import 'package:flutter/material.dart';

import 'core/app_constants.dart';
import 'features/route_planner/route_planner_screen.dart';

void main() {
  runApp(const ExpoGoApp());
}

class ExpoGoApp extends StatelessWidget {
  const ExpoGoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple)),
      home: const RoutePlannerScreen(),
    );
  }
}
