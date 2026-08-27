/// Uma categoria de expositor.
///
/// Schema pronto desde já para a associação N:N com expositores, mesmo que
/// a busca por categoria seja funcionalidade de Prioridade 2/3 e não seja
/// exposta na UI ainda (ver `docs/requisitos_v2.md`, RF22–RF29).
class Categoria {
  final String id;
  final String name;

  const Categoria({required this.id, required this.name});

  @override
  String toString() => 'Categoria($id, $name)';

  @override
  bool operator ==(Object other) => other is Categoria && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
