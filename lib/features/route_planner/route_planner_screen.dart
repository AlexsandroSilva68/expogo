import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../../data/repositories/graph_repository.dart';
import '../../domain/confidence/expected_leg_distances.dart';
import '../../domain/graph/graph_node.dart';
import '../../domain/graph/navigable_graph.dart';
import '../../domain/navigation/navigation_instruction_deriver.dart';
import '../../domain/routing/astar.dart';
import '../../domain/routing/route_result.dart';
import '../calibration/calibration_screen.dart';

/// Tela mínima para validar o A* de ponta a ponta: escolher origem e
/// destino entre os nós do grafo persistido no SQLite e ver o caminho
/// calculado.
///
/// Não é a UI final do app — segue servindo apenas para validação manual.
class RoutePlannerScreen extends StatefulWidget {
  final Database database;

  const RoutePlannerScreen({required this.database, super.key});

  @override
  State<RoutePlannerScreen> createState() => _RoutePlannerScreenState();
}

class _RoutePlannerScreenState extends State<RoutePlannerScreen> {
  final AStarRouter _router = const AStarRouter();

  NavigableGraph? _graph;
  String? _startId;
  String? _goalId;
  RouteResult? _result;

  @override
  void initState() {
    super.initState();
    _loadGraph();
  }

  Future<void> _loadGraph() async {
    final graph = await GraphRepository(widget.database).loadGraph();
    if (!mounted) return;
    setState(() {
      _graph = graph;
      _startId = graph.nodes.first.id;
      _goalId = graph.nodes.last.id;
    });
  }

  void _startNavigation(List<GraphNode> path) {
    final instructions = const NavigationInstructionDeriver().derive(path);
    final expectedLegDistances = deriveExpectedLegDistances(
      path: path,
      graph: _graph!,
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CalibrationScreen(
          referenceName: path.first.name,
          instructions: instructions,
          expectedLegDistances: expectedLegDistances,
        ),
      ),
    );
  }

  void _calculateRoute() {
    final graph = _graph;
    final startId = _startId;
    final goalId = _goalId;
    if (graph == null || startId == null || goalId == null) return;

    setState(() {
      _result = _router.findRoute(graph, startId: startId, goalId: goalId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final graph = _graph;

    return Scaffold(
      appBar: AppBar(title: const Text('ExpoGo — Teste de rota (Módulo 1)')),
      body: graph == null
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _NodeDropdown(
                      label: 'Origem',
                      nodes: graph.nodes,
                      value: _startId!,
                      onChanged: (id) => setState(() => _startId = id),
                    ),
                    const SizedBox(height: 12),
                    _NodeDropdown(
                      label: 'Destino',
                      nodes: graph.nodes,
                      value: _goalId!,
                      onChanged: (id) => setState(() => _goalId = id),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _calculateRoute,
                      child: const Text('Calcular rota'),
                    ),
                    const SizedBox(height: 24),
                    Expanded(child: _RouteResultView(result: _result)),
                    if (_result case RouteFound(:final path))
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.navigation),
                          label: const Text('Iniciar navegação'),
                          onPressed: () => _startNavigation(path),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _NodeDropdown extends StatelessWidget {
  final String label;
  final List<GraphNode> nodes;
  final String value;
  final ValueChanged<String> onChanged;

  const _NodeDropdown({
    required this.label,
    required this.nodes,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      items: [
        for (final node in nodes)
          DropdownMenuItem(value: node.id, child: Text(node.name)),
      ],
      onChanged: (id) {
        if (id != null) onChanged(id);
      },
    );
  }
}

class _RouteResultView extends StatelessWidget {
  final RouteResult? result;

  const _RouteResultView({required this.result});

  @override
  Widget build(BuildContext context) {
    final result = this.result;
    if (result == null) {
      return const Center(child: Text('Escolha origem e destino e calcule a rota.'));
    }

    return switch (result) {
      // O custo total da rota é peso relativo de planta, não distância em
      // metros — e por isso não é exibido (CLAUDE.md §7.1). O que a tela
      // mostra é o caminho em si.
      RouteFound(:final path) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Caminho (${path.length} pontos):',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: path.length,
                itemBuilder: (context, index) {
                  final node = path[index];
                  return ListTile(
                    dense: true,
                    leading: CircleAvatar(child: Text('${index + 1}')),
                    title: Text(node.name),
                  );
                },
              ),
            ),
          ],
        ),
      RouteNotFound() => const Center(child: Text('Nenhuma rota encontrada entre os pontos escolhidos.')),
    };
  }
}
