import 'package:flutter/material.dart';

import '../../app/navigation_session_controller.dart';
import '../../app/navigation_session_status.dart';
import '../../domain/graph/navigable_graph.dart';
import '../place_selection/origin_selection_screen.dart';

/// Entry point de produção do ExpoGo.
///
/// Prova técnica de que o app está executando sobre a **base espacial
/// real** — não a implementação final. Não navega para lugar nenhum depois
/// de `ready`: seleção de origem/destino, rota, instruções e checkpoints
/// pertencem às próximas fases.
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

  const AppBootScreen({super.key, this.controller, this.autoInitialize = true});

  @override
  State<AppBootScreen> createState() => _AppBootScreenState();
}

class _AppBootScreenState extends State<AppBootScreen> {
  late final NavigationSessionController _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? NavigationSessionController();
    if (widget.autoInitialize) {
      // Disparado sem `await`: a primeira renderização (estado `loading`)
      // já acontece antes de qualquer I/O de banco/importação terminar.
      _controller.initialize();
    }
  }

  @override
  void dispose() {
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
          NavigationSessionStatus.ready => _BootReadyView(
            graph: _controller.graph!,
            controller: _controller,
          ),
          NavigationSessionStatus.error => _BootErrorView(
            message: _controller.errorMessage ?? 'Erro desconhecido.',
            onRetry: _controller.retry,
          ),
        };
      },
    );
  }
}

class _BootLoadingView extends StatelessWidget {
  const _BootLoadingView();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Carregando base espacial…'),
          ],
        ),
      ),
    );
  }
}

class _BootReadyView extends StatelessWidget {
  final NavigableGraph graph;
  final NavigationSessionController controller;

  const _BootReadyView({required this.graph, required this.controller});

  @override
  Widget build(BuildContext context) {
    // Contagens lidas do grafo carregado, não hardcoded: uma futura
    // regeneração da base não deve exigir editar este texto.
    final nodeCount = graph.nodes.length;
    final edgeCount = graph.edges.length;

    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.explore, size: 48),
            const SizedBox(height: 16),
            const Text('ExpoGo', style: TextStyle(fontSize: 24)),
            const SizedBox(height: 8),
            const Text('Base espacial carregada'),
            const SizedBox(height: 4),
            Text('$nodeCount pontos · $edgeCount conexões'),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => OriginSelectionScreen(controller: controller),
                ),
              ),
              child: const Text('Iniciar navegação'),
            ),
          ],
        ),
      ),
    );
  }
}

class _BootErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _BootErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 16),
              const Text('Não foi possível carregar a base espacial'),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: onRetry,
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
