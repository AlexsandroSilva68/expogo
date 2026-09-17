import 'package:flutter/material.dart';

import 'core/app_constants.dart';
import 'features/boot/app_boot_screen.dart';

/// Nenhum `await` antes de `runApp()`: abrir o banco, garantir a base
/// espacial real e carregar o grafo é responsabilidade assíncrona do
/// `NavigationSessionController`, orquestrada por `AppBootScreen` depois da
/// primeira renderização — nunca antes dela.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ExpoGoApp());
}

class ExpoGoApp extends StatelessWidget {
  const ExpoGoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),
      home: const AppBootScreen(),
    );
  }
}
