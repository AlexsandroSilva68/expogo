import 'package:expogo/domain/map/map_frame.dart';

/// Oráculo **independente** da geometria física (M3.2.3A), para os testes
/// não repetirem a falsa segurança de "o grafo está certo porque bate com o
/// grafo".
///
/// Os retângulos foram **medidos na planta oficial** (pixel da imagem,
/// +y para baixo) na auditoria M3.2.3, e conferidos contra a ordem de
/// fileira da planilha validada (Q121: Rua 7 ao norte, Rua 5 ao sul,
/// Avenida K a oeste, Avenida L a leste; "NATUARTE → 5L TREVISAN"). A
/// imagem da planta **não** é versionada; estes números são o que se
/// precisa dela para testar, e qualquer mudança neles deve ser revisada por
/// uma pessoa contra a planta.
///
/// Desde o M3.2.3B (lote central da Rua 7 aplicado) a regressão espacial
/// da 5L TREVISAN é exigida, e o oráculo cobre também CROMUS (G→H) e a
/// transição N→O (ALUMÍNIO / LEHAVÍ).
class PlantaRect {
  final String nome;
  final double minX, minY, maxX, maxY;

  const PlantaRect(this.nome, this.minX, this.minY, this.maxX, this.maxY);

  bool contains(MapPoint p) =>
      p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY;

  @override
  String toString() => '$nome[$minX..$maxX × $minY..$maxY]';
}

/// Regiões medidas na planta para o caso-âncora da 5L TREVISAN.
abstract final class PlantaOracle {
  /// Corredor da Rua 7 no trecho central (Avenida G → Avenida N).
  static const rua7Central = PlantaRect('Rua 7 central', 1030, 1852, 2135, 1886);

  /// Faixa da Avenida L (circulação vertical), da Rua 8 à Rua 7.
  static const avenidaL = PlantaRect('Avenida L', 1799, 1640, 1830, 1890);

  /// Stand RIBEIRO E PAVANI (fileira norte da Rua 7, K–L).
  static const ribeiro = PlantaRect('RIBEIRO E PAVANI', 1657, 1678, 1799, 1852);

  /// Stand 5L TREVISAN (fileira sul da Rua 7, K–L). Só a faixa ao longo da
  /// rua e o início do stand; a profundidade não é usada.
  static const cincoL = PlantaRect('5L TREVISAN', 1709, 1887, 1799, 1960);

  /// Stand NATUARTE, vizinho a oeste da 5L na mesma fileira.
  static const natuarte = PlantaRect('NATUARTE', 1657, 1887, 1709, 1960);

  // --- M3.2.3B: medidas na planta (pixel saturado = stand; fundo, letreiro
  // cinza e borda fina = circulação), sem ler nos.csv nem arestas.csv.

  /// Stand CROMUS DECORAÇÕES ao norte da Rua 7, entre as Avenidas G e H.
  static const cromusNorte = PlantaRect('CROMUS norte', 1043, 1784, 1185, 1850);

  /// Stand CROMUS DECORAÇÕES ao sul da Rua 7, entre as Avenidas G e H.
  static const cromusSul = PlantaRect('CROMUS sul', 1043, 1888, 1185, 2111);

  /// Stand ALUMÍNIO NACIONAL / THIKA (com a faixa ciano), ao norte da
  /// Rua 7 entre as Avenidas N e O.
  static const aluminio = PlantaRect('ALUMÍNIO NACIONAL', 2187, 1827, 2263, 1869);

  /// Stand LEHAVÍ (com a faixa ciano), ao sul da Rua 7 entre N e O.
  static const lehavi = PlantaRect('LEHAVÍ', 2187, 1905, 2263, 2016);

  /// Circulação da Rua 7 entre as Avenidas N e O — livre de y 1870 a 1904
  /// entre os dois stands — de borda a borda das Avenidas N e O.
  static const rua7NO = PlantaRect('Rua 7 N–O', 2116, 1870, 2290, 1904);

  /// Circulação da Avenida G junto à Rua 7 (livre de x 1018 a 1042).
  static const avenidaG = PlantaRect('Avenida G', 1018, 1780, 1042, 1900);

  /// Circulação da Avenida N junto à Rua 7 (livre de x 2116 a 2186).
  static const avenidaN = PlantaRect('Avenida N', 2116, 1780, 2186, 1950);

  /// Circulação da Avenida O junto à Rua 7 (livre de x 2264 a 2290).
  static const avenidaO = PlantaRect('Avenida O', 2264, 1780, 2290, 1950);

  // --- F5.1A (Anexo Oeste): medidas na planta com o mesmo critério (pixel
  // saturado = stand). Faixas livres conferidas nas três faixas C–D, D–E e
  // E–F; colunas livres das avenidas entre y 2041 e 2552.

  /// Circulação da Rua 5 no anexo (Avenida C a F): livre de y 2218 a 2242.
  static const rua5Anexo = PlantaRect('Rua 5 anexo', 387, 2218, 800, 2242);

  /// Circulação da Rua 4 no anexo (Avenida C a F): livre de y 2418 a 2451.
  static const rua4Anexo = PlantaRect('Rua 4 anexo', 387, 2418, 800, 2451);

  /// Circulação da Avenida F entre a Rua 5 do salão principal (y 2160) e a
  /// Rua 4 do anexo — livre de x 787 a 816: o degrau da Rua 5 passa nela.
  static const avenidaFAnexo = PlantaRect(
    'Avenida F anexo',
    787,
    2153,
    816,
    2451,
  );

  /// Circulação da Avenida C no anexo — coluna livre de x 340 a 403 (o
  /// acesso do POI028, SALA DE REUNIÃO, corre por ela).
  static const avenidaCAnexo = PlantaRect(
    'Avenida C anexo',
    340,
    2041,
    403,
    2552,
  );

  /// Rua 5 do salão principal a leste da Avenida F (faixa F–G livre de y
  /// 2153 a 2177): o nível em que o cruzamento Rua 5 × Avenida F fica.
  static const rua5FG = PlantaRect('Rua 5 F–G', 787, 2153, 1030, 2177);

  /// Quarteirões de stands do anexo, entre as colunas livres das avenidas
  /// (C ≤ 403, D 496–525, E 639–664, F 787–816) e as faixas livres das ruas
  /// (Rua 6 2016–2061, Rua 5 2218–2242, Rua 4 2418–2451, Rua 3 2539–2564).
  static const quarteiroesAnexo = [
    PlantaRect('Anexo C–D, Rua 6–Rua 5', 404, 2062, 495, 2217),
    PlantaRect('Anexo D–E, Rua 6–Rua 5', 526, 2062, 638, 2217),
    PlantaRect('Anexo E–F, Rua 6–Rua 5', 665, 2062, 786, 2217),
    PlantaRect('Anexo C–D, Rua 5–Rua 4', 404, 2243, 495, 2417),
    PlantaRect('Anexo D–E, Rua 5–Rua 4', 526, 2243, 638, 2417),
    PlantaRect('Anexo E–F, Rua 5–Rua 4', 665, 2243, 786, 2417),
    PlantaRect('Anexo C–D, Rua 4–Rua 3', 404, 2452, 495, 2538),
    PlantaRect('Anexo D–E, Rua 4–Rua 3', 526, 2452, 638, 2538),
    PlantaRect('Anexo E–F, Rua 4–Rua 3', 665, 2452, 786, 2538),
  ];

  /// Se toda a linha [polyline] fica dentro da união de [regioes]
  /// (amostrada a cada unidade da planta).
  static bool linhaDentro(List<MapPoint> polyline, List<PlantaRect> regioes) {
    bool dentro(MapPoint p) => regioes.any((r) => r.contains(p));
    if (polyline.length == 1) return dentro(polyline.single);
    for (var i = 1; i < polyline.length; i++) {
      final a = polyline[i - 1], b = polyline[i];
      final n = ((b.x - a.x).abs() + (b.y - a.y).abs()).ceil().clamp(1, 1 << 20);
      for (var k = 0; k <= n; k++) {
        final t = k / n;
        if (!dentro(MapPoint(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t))) {
          return false;
        }
      }
    }
    return true;
  }

  /// Se o segmento [a]→[b] passa por dentro de [r] (amostrado a cada
  /// unidade da planta — suficiente para retângulos de dezenas de pixels).
  static bool segmentoCruza(MapPoint a, MapPoint b, PlantaRect r) {
    final n = ((b.x - a.x).abs() + (b.y - a.y).abs()).ceil().clamp(1, 1 << 20);
    for (var i = 0; i <= n; i++) {
      final t = i / n;
      if (r.contains(MapPoint(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t))) {
        return true;
      }
    }
    return false;
  }

  /// Se alguma parte da linha [polyline] passa por dentro de [r].
  static bool linhaCruza(List<MapPoint> polyline, PlantaRect r) {
    for (var i = 1; i < polyline.length; i++) {
      if (segmentoCruza(polyline[i - 1], polyline[i], r)) return true;
    }
    return polyline.length == 1 && r.contains(polyline.single);
  }
}
