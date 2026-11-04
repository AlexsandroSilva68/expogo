import '../graph/graph_node.dart';
import '../spatial/spatial_coordinate_transform.dart';

/// Ponto no referencial da planta: pixel da imagem, **+y para baixo**.
///
/// Tipo próprio, e não `Offset`, para o domínio continuar sem dependência
/// de Flutter/`dart:ui`. A UI converte na hora de desenhar.
class MapPoint {
  final double x;
  final double y;

  const MapPoint(this.x, this.y);

  @override
  bool operator ==(Object other) =>
      other is MapPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'MapPoint($x, $y)';
}

/// Segmento reto entre dois pontos da planta.
class MapSegment {
  final MapPoint a;
  final MapPoint b;

  const MapSegment(this.a, this.b);

  @override
  String toString() => 'MapSegment($a, $b)';
}

/// Referencial visual do mapa (M3): o retângulo da planta, em pixels da
/// imagem, e a projeção de nós do grafo para dentro dele.
///
/// ## Dois números que não se confundem
///
/// - [width] × [height] é o **tamanho da planta** (2918 × 3040 na ABCasa):
///   o espaço em que o mapa é desenhado.
/// - `transform.maxImageY` é o **eixo de reflexão** derivado da base (o
///   maior `y` dos nós, 2820). Não é a altura da imagem.
///
/// A projeção só desfaz a reflexão da fronteira de importação
/// (`CLAUDE.md` §7.4): `x` passa direto e `y` volta a ser o `y` do CSV, via
/// [SpatialCoordinateTransform.toImageY]. Nenhuma coordenada é recalculada
/// nem ajustada aqui.
///
/// Não conhece zoom, widget, rota nem sessão: é só geometria.
class MapFrame {
  /// Largura da planta oficial da ABCasa (revisão 1), em pixels. O app usa
  /// o quadro do manifesto do pacote (`SpatialPackage.frameFor`); estes
  /// valores ficam como referência fixa dos testes e de ferramentas.
  static const double abcasaWidth = 2918;

  /// Altura da planta oficial da ABCasa (revisão 1), em pixels.
  static const double abcasaHeight = 3040;

  final double width;
  final double height;
  final SpatialCoordinateTransform transform;

  MapFrame({
    required this.width,
    required this.height,
    required this.transform,
  }) {
    if (width <= 0 || height <= 0) {
      throw ArgumentError('Referencial do mapa precisa de área positiva: '
          '${width}x$height');
    }
  }

  /// Referencial da planta da ABCasa (revisão 1) com a transformação da
  /// base. As telas não o usam: recebem o quadro do manifesto.
  factory MapFrame.abcasa(SpatialCoordinateTransform transform) => MapFrame(
        width: abcasaWidth,
        height: abcasaHeight,
        transform: transform,
      );

  /// Posição de [node] na planta.
  MapPoint project(GraphNode node) => projectDomain(node.x, node.y);

  /// Posição na planta de uma coordenada de domínio qualquer — por exemplo
  /// um ponto do traçado de uma aresta. Mesma transformação dos nós.
  MapPoint projectDomain(double x, double domainY) =>
      MapPoint(x, transform.toImageY(domainY));

  /// Se [point] está dentro do retângulo da planta (bordas incluídas).
  bool contains(MapPoint point) =>
      point.x >= 0 && point.x <= width && point.y >= 0 && point.y <= height;
}
