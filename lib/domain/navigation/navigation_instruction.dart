import '../graph/graph_node.dart';
import 'navigation_instruction_type.dart';

/// Uma instrução de navegação associada ao nó do caminho em que ela ocorre.
class NavigationInstruction {
  final NavigationInstructionType type;
  final GraphNode node;

  const NavigationInstruction({required this.type, required this.node});

  @override
  String toString() => 'NavigationInstruction($type, ${node.id})';
}
