import 'base_espacial_types.dart';

/// Uma linha de `nos.csv` já interpretada, **ainda em coordenada de
/// imagem**.
///
/// Preserva os campos de origem como estão no arquivo. A conversão do eixo
/// Y para a convenção do domínio (+y para cima) é feita adiante, pela
/// `SpatialCoordinateTransform`, e a coordenada de imagem continua
/// disponível aqui para a renderização da rota sobre a planta
/// (`CLAUDE.md` §7.4).
class BaseEspacialNodeRow {
  final String id;
  final BaseEspacialNodeType tipo;
  final String rotulo;

  /// Coordenada `x` da planta. Não sofre conversão.
  final double x;

  /// Coordenada `y` **em coordenada de imagem** (+y para baixo), exatamente
  /// como veio do CSV. Nunca use este valor diretamente no domínio.
  final double imageY;

  final String? rua;
  final String? avenida;
  final String? idExpositor;
  final String? lado;

  /// `TERMINAL` nos banheiros de fim de via — relevante para o texto das
  /// instruções (Fase 3). Carregado e preservado, sem regra de negócio
  /// aplicada nesta fase.
  final String? modeloWc;

  /// Zona do nó (`FEIRA`, `TERMINAL`, `PORTAO`, `INTERIOR` ou vazio).
  /// Carregado e preservado; as regras de zona pública são da Fase 4.
  final String? zona;

  const BaseEspacialNodeRow({
    required this.id,
    required this.tipo,
    required this.rotulo,
    required this.x,
    required this.imageY,
    required this.rua,
    required this.avenida,
    required this.idExpositor,
    required this.lado,
    required this.modeloWc,
    required this.zona,
  });

  @override
  String toString() => 'BaseEspacialNodeRow($id, ${tipo.csvValue})';
}

/// Uma linha de `arestas.csv` já interpretada.
class BaseEspacialEdgeRow {
  final String id;
  final String origemId;
  final String destinoId;

  /// **Custo geométrico relativo em unidades da planta — não é metro**
  /// (`CLAUDE.md` §7.1). Nunca converter, nunca exibir.
  final double peso;

  final BaseEspacialEdgeType tipo;

  /// Via (rua/avenida) à qual a aresta pertence. É o que permite contar
  /// mudanças de via no roteamento (Fase 2) e agrupar trechos nas
  /// instruções (Fase 3). Pode ser vazia em arestas de acesso.
  final String? via;

  final String sentido;

  const BaseEspacialEdgeRow({
    required this.id,
    required this.origemId,
    required this.destinoId,
    required this.peso,
    required this.tipo,
    required this.via,
    required this.sentido,
  });

  @override
  String toString() =>
      'BaseEspacialEdgeRow($id, $origemId -> $destinoId, ${tipo.csvValue})';
}
