import 'package:flutter/material.dart';

import 'app/navigation_session_controller.dart';
import 'core/app_constants.dart';
import 'data/metrics/metrics_queue.dart';
import 'domain/catalog/place.dart';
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
  /// arquivo SQLite próprio — separado da base espacial. Fluxo v1: dados
  /// por edição, com a preparação (backup e migração de um v0) na primeira
  /// abertura.
  ///
  /// Aberto **depois** do boot, na edição ativa (app do comprador: a
  /// edição pode ter sido trocada no boot seguro), e **por conta**: só com
  /// login, num banco que é só daquela conta. Sem login, o escopo tem
  /// `store` nulo e as telas omitem os recursos do Minha Feira. Ao sair da
  /// conta, o banco dela é fechado; ao entrar com outra, abre o dela.
  MinhaFeiraStore? _store;
  String? _storeAccount;
  NavigationSessionController? _controller;

  void _onBooted(NavigationSessionController controller) {
    if (_controller != null) return;
    _controller = controller;
    controller.account.addListener(_syncStore);
    _syncStore();
  }

  /// Abre ou fecha o banco conforme a conta em uso. A conta é conhecida
  /// pelo e-mail, que chega depois de o servidor confirmar a sessão.
  void _syncStore() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final account = controller.account;
    final email = account.signedIn ? account.email : null;
    final key = email == null ? null : MinhaFeiraV1Activation.accountKey(email);
    if (key == _storeAccount) return;
    final previous = _store;
    MinhaFeiraStore? next;
    if (key != null) {
      final editionId = controller.activeEditionId!;
      next = MinhaFeiraV1Activation.createStoreForAccount(
        accountKey: key,
        editionId: editionId,
      )..load();
      // Favoritos e visitas marcadas viram métricas do expositor (só os
      // eventos; nunca gastos nem orçamento, e nunca a conta).
      next.onMetric = (kind, expositorId) {
        final metric = MetricKind.values.firstWhere((k) => k.wire == kind);
        controller.recordMetric(metric, Place(
          id: 'expositor:$expositorId', type: PlaceType.expositor,
          displayName: expositorId, technicalId: expositorId));
      };
    }
    setState(() {
      _store = next;
      _storeAccount = key;
    });
    // Fecha o banco da conta anterior depois de as telas trocarem de store.
    if (previous != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  @override
  void dispose() {
    _controller?.account.removeListener(_syncStore);
    _store?.dispose();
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
      home: AppBootScreen(onReady: _onBooted),
    );
  }
}
