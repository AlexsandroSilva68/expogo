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

  // --- F5.1B (Ala Leste): mesmo critério. Faixas livres das ruas medidas
  // nas colunas O–P, P–Q e Q–R; colunas livres das avenidas.

  /// Circulação da Rua 8 leste (Avenida O a R): livre de y 1700 a 1755.
  static const rua8Leste = PlantaRect('Rua 8 leste', 2261, 1700, 2734, 1755);

  /// Trecho N–O da Rua 8 (nível leste): livre de y 1712 a 1791.
  static const rua8NO = PlantaRect('Rua 8 N–O', 2118, 1712, 2290, 1791);

  /// Circulação da Rua 7 leste (Avenida N a R): livre de y 1870 a 1903.
  static const rua7Leste = PlantaRect('Rua 7 leste', 2118, 1870, 2734, 1903);

  /// Rua 7 além da Avenida R (até o WC026): livre de y 1831 a 1903.
  static const rua7AlemR = PlantaRect('Rua 7 além da R', 2699, 1831, 2860, 1903);

  /// Circulação da Rua 4 leste (Avenida O a R): livre de y 2299 a 2342.
  static const rua4Leste = PlantaRect('Rua 4 leste', 2261, 2299, 2734, 2342);

  /// Colunas livres das Avenidas N, O, P, Q e R na Ala Leste.
  static const avenidaNLeste = PlantaRect('Avenida N leste', 2118, 1431, 2186, 2297);
  static const avenidaOLeste = PlantaRect('Avenida O leste', 2261, 1431, 2290, 2342);
  static const avenidaPLeste = PlantaRect('Avenida P leste', 2361, 1431, 2394, 2342);
  static const avenidaQLeste = PlantaRect('Avenida Q leste', 2570, 1431, 2603, 2342);
  static const avenidaRLeste = PlantaRect('Avenida R leste', 2699, 1431, 2734, 2342);

  /// Quarteirões de stands da Ala Leste, entre as colunas livres das
  /// avenidas e as faixas livres das ruas corrigidas.
  static const quarteiroesLeste = [
    PlantaRect('Leste O–P, Rua 9–Rua 8', 2291, 1430, 2360, 1699),
    PlantaRect('Leste P–Q, Rua 9–Rua 8', 2395, 1430, 2569, 1699),
    PlantaRect('Leste Q–R, Rua 9–Rua 8', 2604, 1430, 2698, 1699),
    PlantaRect('Leste O–P, Rua 8–Rua 7', 2291, 1756, 2360, 1869),
    PlantaRect('Leste P–Q, Rua 8–Rua 7', 2395, 1756, 2569, 1869),
    PlantaRect('Leste Q–R, Rua 8–Rua 7', 2604, 1756, 2698, 1869),
    PlantaRect('Leste O–P, Rua 7–Rua 6', 2291, 1904, 2360, 2017),
    PlantaRect('Leste P–Q, Rua 7–Rua 6', 2395, 1904, 2569, 2017),
    PlantaRect('Leste Q–R, Rua 7–Rua 6', 2604, 1904, 2698, 2017),
    PlantaRect('Leste O–P, Rua 6–Rua 4', 2291, 2056, 2360, 2298),
    PlantaRect('Leste P–Q, Rua 6–Rua 4', 2395, 2056, 2569, 2298),
    PlantaRect('Leste Q–R, Rua 6–Rua 4', 2604, 2056, 2698, 2298),
    // Ao sul da Rua 4: DOLCE HOME, IMPORIENTE, ZEIN e INTERPONTE.
    PlantaRect('Leste O–P, sul da Rua 4', 2291, 2343, 2360, 2428),
    PlantaRect('Leste P–Q, sul da Rua 4', 2398, 2343, 2569, 2482),
    PlantaRect('Leste Q–R, sul da Rua 4', 2604, 2343, 2698, 2482),
  ];

  // --- F5.1B, Rua 15 entre as Avenidas Q e R (passagem confirmada pelo
  // usuário: pelo vão entre NIX HOUSE e CLEAN TECH até o nível da Rua 14).

  /// Stand NIX HOUSE.
  static const nixHouse = PlantaRect('NIX HOUSE', 2604, 426, 2671, 530);

  /// Stand CLEAN TECH.
  static const cleanTech = PlantaRect('CLEAN TECH', 2692, 347, 2721, 530);

  /// Rua 15 entre a Avenida Q e o vão: piso livre de y 399 a 426.
  static const rua15QVao = PlantaRect('Rua 15 Q–vão', 2570, 399, 2691, 426);

  /// Vão estreito entre NIX HOUSE e CLEAN TECH (livre de x 2672 a 2691).
  static const vaoNixClean = PlantaRect('vão NIX/CLEAN', 2672, 399, 2691, 545);

  /// Piso da Rua 14 entre o vão e a Avenida R (livre de y 531 a 573).
  static const rua14VaoR = PlantaRect('Rua 14 vão–R', 2672, 531, 2734, 573);

  // --- F5.1B.1, validação física (teste no Android): coluna de stands a
  // leste da Avenida R e a ponta norte da Avenida R.

  /// Avenida R ao norte da Rua 14: faixa entre CLEAN TECH e a parede
  /// diagonal (em x 2728 o piso começa em y 439; em y 445 vai de 2722 a 2734).
  static const avenidaRNorte = PlantaRect('Avenida R norte', 2722, 445, 2734, 573);

  /// Corredores das ruas a leste da Avenida R, até a parede (x 2825).
  static const rua11AlemR = PlantaRect('Rua 11 além da R', 2722, 878, 2825, 947);
  static const rua10AlemR = PlantaRect('Rua 10 além da R', 2722, 1174, 2825, 1216);
  static const rua9AlemR = PlantaRect('Rua 9 além da R', 2722, 1357, 2825, 1468);

  /// Rua 6 a leste de R: a faixa (2048–2077) não contém o eixo 2041.
  static const rua6AlemR = PlantaRect('Rua 6 além da R', 2722, 2048, 2825, 2077);
  static const rua4AlemR = PlantaRect('Rua 4 além da R', 2722, 2287, 2825, 2342);

  /// Stands da coluna entre a Avenida R e a parede leste.
  static const fuXing = PlantaRect('FU XING / COSY', 2735, 949, 2808, 1173);
  static const lpHouse = PlantaRect('LP HOUSE', 2735, 1217, 2808, 1285);
  static const maxeb = PlantaRect('MAXEB', 2735, 1288, 2808, 1356);
  static const ttBrasil = PlantaRect('TT BRASIL', 2734, 1469, 2811, 1685);
  static const lt = PlantaRect('L&T IMPORTADORA', 2735, 1688, 2810, 1760);
  static const sakoes = PlantaRect('SAKÕES', 2734, 1762, 2811, 1830);
  static const rioOuroNorte = PlantaRect('RIO DE OURO norte', 2735, 1904, 2811, 2046);
  static const rioOuroSul = PlantaRect('RIO DE OURO sul', 2735, 2079, 2811, 2285);
  static const clink = PlantaRect('CLINK IMPORT', 2735, 575, 2810, 877);
  static const colunaLesteDeR = [
    clink,
    fuXing,
    lpHouse,
    maxeb,
    ttBrasil,
    lt,
    sakoes,
    rioOuroNorte,
    rioOuroSul,
  ];

  /// Stands do quarteirão Q–R vizinhos (onde os pontos antigos caíam).
  static const amigold = PlantaRect('AMIGOLD', 2604, 809, 2698, 911);
  static const cascavel = PlantaRect('CASCAVEL', 2604, 949, 2698, 1172);
  static const topUtil = PlantaRect('TOP ÚTIL', 2604, 1217, 2698, 1285);
  static const allmix = PlantaRect('ALLMIX', 2604, 1288, 2698, 1398);
  static const keHome = PlantaRect('KE HOME', 2604, 1430, 2698, 1698);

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
