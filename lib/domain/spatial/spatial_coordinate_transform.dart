/// Transformação explícita e reversível entre a coordenada de imagem da
/// planta (origem no topo, **+y para baixo**) e a coordenada do domínio do
/// ExpoGo (**+y para cima**).
///
/// Ver `CLAUDE.md` §7.4 (decisão 5). Os CSVs da base espacial trazem
/// coordenada de imagem; todo o domínio a jusante (roteamento, instruções,
/// sensores) trabalha com +y para cima, convenção já validada fisicamente
/// no Módulo 4 (`compassAngleToMathAngle`).
///
/// A conversão acontece **apenas na fronteira de importação** e é uma
/// reflexão vertical pura:
///
/// ```
/// yDominio = maxY - yImagem
/// yImagem  = maxY - yDominio
/// ```
///
/// Como é uma reflexão (involução), a mesma fórmula serve nos dois
/// sentidos, e aplicá-la duas vezes devolve o valor original. O eixo `x`
/// nunca é alterado.
///
/// Uma reflexão não altera custos relativos entre arestas — só a orientação
/// do eixo.
///
/// > **Atenção ao produto vetorial.** Em coordenada de imagem (+y para
/// > baixo), `cross > 0` significa **direita**. Já no domínio (+y para
/// > cima), `cross > 0` significa **esquerda**. Confundir os dois troca
/// > esquerda por direita de forma sistemática.
class SpatialCoordinateTransform {
  /// Maior valor de `y` em coordenada de imagem presente na base. É o
  /// eixo de reflexão — usar um valor diferente desloca todo o grafo.
  final double maxImageY;

  const SpatialCoordinateTransform({required this.maxImageY});

  /// Deriva a transformação a partir dos valores de `y` (em coordenada de
  /// imagem) de toda a base carregada.
  ///
  /// Lança [ArgumentError] se a coleção estiver vazia: sem nenhum ponto
  /// não existe eixo de reflexão, e adotar um valor padrão silencioso
  /// deslocaria o grafo inteiro sem erro visível.
  factory SpatialCoordinateTransform.fromImageYValues(
    Iterable<double> imageYValues,
  ) {
    if (imageYValues.isEmpty) {
      throw ArgumentError(
        'Não é possível derivar a transformação de coordenadas de uma base '
        'vazia: não há eixo de reflexão.',
      );
    }
    return SpatialCoordinateTransform(
      maxImageY: imageYValues.reduce((a, b) => a > b ? a : b),
    );
  }

  /// Converte `y` de coordenada de imagem (+y para baixo) para coordenada
  /// de domínio (+y para cima).
  double toDomainY(double imageY) => maxImageY - imageY;

  /// Converte `y` de coordenada de domínio (+y para cima) de volta para
  /// coordenada de imagem (+y para baixo) — usado pela renderização da rota
  /// sobre a planta.
  double toImageY(double domainY) => maxImageY - domainY;

  @override
  String toString() => 'SpatialCoordinateTransform(maxImageY: $maxImageY)';
}
