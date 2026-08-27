import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'core/app_constants.dart';
import 'data/db/app_database.dart';
import 'data/db/corridor_seeder.dart';
import 'features/route_planner/route_planner_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final dbPath = p.join(await getDatabasesPath(), 'expogo.db');
  final database = await AppDatabase.open(dbPath);
  await CorridorSeeder(database).seedIfEmpty();

  runApp(ExpoGoApp(database: database));
}

class ExpoGoApp extends StatelessWidget {
  final Database database;

  const ExpoGoApp({required this.database, super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple)),
      home: RoutePlannerScreen(database: database),
    );
  }
}
