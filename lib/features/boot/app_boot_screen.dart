import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../app/navigation_session_status.dart';
import '../../core/design/expogo_colors.dart';
import '../../core/design/expogo_dimensions.dart';
import '../../core/design/expogo_wordmark.dart';
import '../shell/app_shell.dart';

/// Entry point de produção do ExpoGo.
///
/// Responsável **apenas pelos estados do boot** da base espacial:
/// carregando, erro (com nova tentativa) e pronto. Quando pronto, entrega
/// a tela ao `HomeScreen`, que é a entrada do produto (Fase 4.6A) e leva
/// ao fluxo de navegação das Fases 4.3–4.5.
///
/// `RoutePlannerScreen` (dropdowns sobre 1.099 nós) deixou de ser o `home`
/// do `MaterialApp` — continua no repositório para uso manual/testes, mas
/// não é mais alcançável a partir do boot de produção.
class AppBootScreen extends StatefulWidget {
  /// Em produção, sempre `null` — o `AppBootScreen` cria seu próprio
  /// controller com o banco/loader reais. Testes injetam um controller com
  /// banco isolado (nunca `inMemoryDatabasePath` compartilhado) e, quando
  /// fizer sentido, um loader controlado.
  final NavigationSessionController? controller;

  /// Sempre `true` em produção. `false` só existe para testes de widget:
  /// `pumpAndSettle()` roda dentro de uma zona `FakeAsync`, incompatível
  /// com o I/O real de abrir SQLite/importar a base (o boot trava
  /// indefinidamente se disparado ali). Com `false`, o teste chama
  /// `controller.initialize()` explicitamente por `tester.runAsync()`, que
  /// roda na zona real — sem isso, não há como testar o boot de verdade
  /// via widget test.
  final bool autoInitialize;

  /// Chamado uma vez, quando o boot fica pronto, com a edição ativa (o
  /// `main.dart` abre o banco do visitante dessa edição).
  final void Function(String editionId)? onReady;

  const AppBootScreen(
      {super.key, this.controller, this.autoInitialize = true, this.onReady});

  @override
  State<AppBootScreen> createState() => _AppBootScreenState();
}

class _AppBootScreenState extends State<AppBootScreen> {
  late final NavigationSessionController _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? NavigationSessionController();
    _controller.addListener(_logBootError);
    _controller.addListener(_notifyReady);
    if (widget.autoInitialize) {
      // Disparado sem `await`: a primeira renderização (estado `loading`)
      // já acontece antes de qualquer I/O de banco/importação terminar.
      _controller.initialize();
    }
  }

  /// Último erro já registrado — cada falha vai ao log uma vez só.
  Object? _loggedError;
  bool _readyNotified = false;

  void _notifyReady() {
    final edition = _controller.activeEditionId;
    if (_readyNotified || _controller.status != NavigationSessionStatus.ready ||
        edition == null) {
      return;
    }
    _readyNotified = true;
    final onReady = widget.onReady;
    if (onReady != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onReady(edition));
    }
  }

  /// O detalhe técnico da falha vai para o log de diagnóstico (logcat),
  /// nunca para a tela: o visitante vê só a mensagem amigável.
  void _logBootError() {
    if (_controller.status != NavigationSessionStatus.error) return;
    final error = _controller.error;
    if (error == null || identical(error, _loggedError)) return;
    _loggedError = error;
    debugPrint('ExpoGo boot: falha ao carregar a base da feira: $error');
  }

  @override
  void dispose() {
    _controller.removeListener(_logBootError);
    _controller.removeListener(_notifyReady);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return switch (_controller.status) {
          NavigationSessionStatus.idle ||
          NavigationSessionStatus.loading => const _BootLoadingView(),
          // Boot pronto: entra no app — abas Início (Home), Mapa,
          // Expositores e Mais. Esta tela continua responsável só pelos
          // estados do boot.
          NavigationSessionStatus.ready => AppShell(
            controller: _controller,
          ),
          NavigationSessionStatus.error => _BootErrorView(
            onRetry: _controller.retry,
          ),
        };
      },
    );
  }
}

/// Abertura do app: a marca aparece já no primeiro frame, enquanto a base
/// espacial é carregada.
class _BootLoadingView extends StatelessWidget {
  const _BootLoadingView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ExpoGoColors.navy,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(ExpoGoSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ExpoGoWordmark(fontSize: 36, onDark: true),
              const SizedBox(height: ExpoGoSpacing.sm),
              Text(
                'Navegue. Descubra. Conecte-se.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Colors.white70,
                ),
              ),
              const SizedBox(height: ExpoGoSpacing.xxl),
              const SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: ExpoGoSpacing.lg),
              Text(
                'Carregando base espacial…',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Falha no boot: mensagem amigável e nova tentativa. O texto técnico do
/// erro não aparece aqui — fica no log (ver `_logBootError`).
class _BootErrorView extends StatelessWidget {
  final VoidCallback onRetry;

  const _BootErrorView({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(ExpoGoSpacing.screen),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 48,
                  color: ExpoGoColors.error,
                ),
                const SizedBox(height: ExpoGoSpacing.lg),
                Text(
                  'Não foi possível carregar os dados da feira',
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: ExpoGoSpacing.sm),
                Text(
                  'Toque em "Tentar novamente". Se o problema continuar, '
                  'feche e abra o ExpoGo.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: ExpoGoSpacing.lg),
                ElevatedButton(
                  onPressed: onRetry,
                  child: const Text('Tentar novamente'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
