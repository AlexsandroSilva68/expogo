import 'package:flutter/material.dart';

import 'core/app_constants.dart';
import 'core/design/expogo_theme.dart';
import 'data/user/minha_feira_store.dart';
import 'data/user/minha_feira_v1_activation.dart';
import 'features/boot/app_boot_screen.dart';
import 'features/shell/app_shell.dart';

/// Nenhum `await` antes de `runApp()`: abrir o banco, garantir a base
/// espacial real e carregar o grafo é responsabilidade assíncrona do
/// `NavigationSessionController`, orquestrada por `AppBootScreen` depois da
/// primeira renderização — nunca antes dela.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ExpoGoApp());
}

class ExpoGoApp extends StatefulWidget {
  const ExpoGoApp({super.key});

  @override
  State<ExpoGoApp> createState() => _ExpoGoAppState();
}

class _ExpoGoAppState extends State<ExpoGoApp> {
  final AppShellLink _link = AppShellLink();

  /// Dados pessoais do visitante (favoritos, visitas, gastos, voz), num
  /// arquivo SQLite próprio — separado da base espacial. Carregado em
  /// segundo plano; a navegação não depende dele. Fluxo v1: dados por
  /// edição, com a preparação (backup e migração de um v0) na primeira
  /// abertura.
  final MinhaFeiraStore _store = MinhaFeiraV1Activation.createStore()..load();

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      theme: ExpoGoTheme.light(),
      // Acima do Navigator: as telas abertas em tela cheia (rota,
      // navegação, chegada, detalhes) também enxergam as abas e os dados.
      builder: (context, child) =>
          ExpoGoAppScope(link: _link, store: _store, child: child!),
      home: const AppBootScreen(),
    );
  }
}
