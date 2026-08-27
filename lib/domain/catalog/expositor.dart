/// Um expositor cadastrado, associado a um nó de acesso do grafo.
///
/// `accessNodeId` referencia o ponto de acesso ao estande no grafo — nunca
/// o interior do estande em si (RN03).
class Expositor {
  final String id;
  final String name;
  final String accessNodeId;

  const Expositor({
    required this.id,
    required this.name,
    required this.accessNodeId,
  });

  @override
  String toString() => 'Expositor($id, $name)';

  @override
  bool operator ==(Object other) => other is Expositor && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
