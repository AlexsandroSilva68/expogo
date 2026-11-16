import '../../domain/catalog/crossing.dart';
import '../../domain/catalog/expositor_approach_point.dart';
import '../../domain/catalog/place.dart';
import '../base_espacial/catalogo_rows.dart';
import 'catalogo_repository.dart';

/// Projeta o catálogo cadastral persistido (`CatalogoRepository`) em
/// [Place] — lugares compreensíveis para o visitante, sem identificadores
/// técnicos (`EXP001`/`P|PA0001`/`WC001`) na apresentação.
///
/// Fica entre `GraphRepository` (estrutura espacial) e `CatalogoRepository`
/// (dados cadastrais persistidos): não faz SQL nenhum próprio, só projeta o
/// que o catálogo já devolve. Não participa do roteamento nem escolhe
/// pontos de aproximação — um expositor com vários pontos continua
/// expondo todos eles através de [approachNodeIdsOfExpositor]; a escolha
/// do melhor é do `MulticriteriaRouter` (Fase 4.4).
class PlaceCatalog {
  final CatalogoRepository _catalogo;

  const PlaceCatalog(this._catalogo);

  /// Expositores como lugares, para uma futura lista de destinos.
  Future<List<Place>> listExpositores() async {
    final rows = await _catalogo.allExpositores();
    return rows.map(_placeOfExpositor).toList();
  }

  /// Todos os expositores com os campos cadastrais reais (categoria,
  /// região, referência) — para a descoberta por categoria e região.
  Future<List<ExpositorCatalogRow>> listExpositorRows() =>
      _catalogo.allExpositores();

  /// Dados cadastrais reais de um expositor (`expositores.csv`): nome,
  /// código, categoria, região e referência próxima — a tela de detalhes
  /// mostra só isso. `null` se o id não existe.
  Future<ExpositorCatalogRow?> expositorDetails(String idExpositor) =>
      _catalogo.expositorById(idExpositor);

  /// POIs cadastrais como lugares — inclui banheiros ([PlaceType.wc],
  /// quando `modeloWc` está preenchido) e POIs comuns ([PlaceType.poi]).
  /// Alguns não têm nó roteável (ver [routableNodeIdOfPoi]); ainda assim
  /// entram nesta listagem cadastral.
  Future<List<Place>> listPois() async {
    final rows = await _catalogo.allPois();
    return rows.map(_placeOfPoi).toList();
  }

  /// POIs e banheiros **como destinos de escolha** (listas e buscas): os
  /// módulos gêmeos — mesmo nome de apresentação **e** nó no mesmo ponto
  /// (ex.: WC007/WC008, "Banheiro — Rua 16 / Avenida Q") — aparecem uma
  /// vez só, pelo primeiro `id_poi`. É o mesmo destino físico, então nada
  /// se perde; gêmeos em pontos diferentes (WC017/WC018) continuam
  /// separados. Regra de catálogo, não de tela (`docs/base_espacial`).
  ///
  /// [listPois] continua sendo a listagem cadastral completa.
  Future<List<Place>> listPoiDestinations() async {
    final seen = <String>{};
    final result = <Place>[];
    final coordsByPoi = await _catalogo.poiNodeCoordinates();
    for (final place in await listPois()) {
      final coords = coordsByPoi[place.technicalId];
      if (coords != null) {
        final key = '${place.type.name}|${place.displayName}|'
            '${coords.$1}|${coords.$2}';
        if (!seen.add(key)) continue;
      }
      result.add(place);
    }
    return result;
  }

  /// Pontos de aproximação com rótulo amigável, reconhecíveis pelo
  /// visitante como origem (`referencias_ponto.csv`).
  Future<List<Place>> listOrigins() async {
    final referencias = await _catalogo.allReferencias();
    final nomesPorExpositor = <String, String>{
      for (final expositor in await _catalogo.allExpositores())
        expositor.idExpositor: expositor.nome,
    };
    return [
      for (final referencia in referencias)
        _placeOfReferencia(referencia, nomesPorExpositor),
    ];
  }

  /// Busca um [Place] pela identidade devolvida em [Place.id]. `null`
  /// quando o id não existe ou tem formato desconhecido.
  Future<Place?> placeById(String id) async {
    final separator = id.indexOf(':');
    if (separator == -1) return null;
    final prefix = id.substring(0, separator);
    final technicalId = id.substring(separator + 1);

    switch (prefix) {
      case 'expositor':
        final row = await _catalogo.expositorById(technicalId);
        return row == null ? null : _placeOfExpositor(row);

      case 'poi':
      case 'wc':
        final row = await _catalogo.poiById(technicalId);
        if (row == null) return null;
        final place = _placeOfPoi(row);
        // O prefixo pedido precisa bater com o tipo real (banheiro x POI
        // comum): evita resolver "poi:WC001" como se fosse um POI comum.
        return place.id == id ? place : null;

      case 'referencia':
        final row = await _catalogo.referenciaOf(technicalId);
        if (row == null) return null;
        final idExpositor = row.idExpositor;
        final expositor = idExpositor == null
            ? null
            : await _catalogo.expositorById(idExpositor);
        return _placeOfReferencia(row, {
          if (expositor != null) expositor.idExpositor: expositor.nome,
        });

      default:
        return null;
    }
  }

  /// Pontos de aproximação **próprios** de um expositor, prontos para a
  /// pergunta "por qual lado você está?" (Fase 4.6A.1).
  ///
  /// O pertencimento é **estrutural**: vem de
  /// `catalogo_referencias.id_expositor`. Nunca de `contains` no rótulo.
  /// Essa distinção é o conserto de um problema real observado no
  /// aparelho — buscar `ZEEK` na lista plana de referências trazia também
  /// pontos da 3UD PLASTIC, cujo `rotulo_app` menciona ZEEK como vizinho.
  ///
  /// Nenhum ponto é colapsado: a lista tem **uma entrada por nó**, mesmo
  /// quando dois lados do estande caem na mesma via. Quando isso acontece,
  /// os pontos daquela via recebem o rótulo completo do cadastro como
  /// contexto, para que o visitante consiga diferenciá-los sem que a
  /// identidade seja trocada por texto.
  ///
  /// Ordenado por `id_ponto` (ordem do cadastro), não por texto: é a ordem
  /// em que os lados foram levantados na planta.
  Future<List<ExpositorApproachPoint>> approachPointsOfExpositor(
    String idExpositor,
  ) async {
    final rows = await _catalogo.referenciasOfExpositor(idExpositor);

    // Quantos pontos próprios deste expositor caem em cada via — é o que
    // decide se o nome da via basta como rótulo curto.
    final pointsPerVia = <String, int>{};
    for (final row in rows) {
      final via = row.via;
      if (via != null) {
        pointsPerVia[via] = (pointsPerVia[via] ?? 0) + 1;
      }
    }

    return [
      for (final row in rows)
        () {
          final via = row.via;
          final ambiguous = via == null || (pointsPerVia[via] ?? 0) > 1;
          return ExpositorApproachPoint(
            nodeId: row.idNo,
            via: via,
            fullLabel: row.rotuloApp,
            label: ambiguous ? row.rotuloApp : via,
            needsContext: ambiguous,
          );
        }(),
    ];
  }

  /// Cruzamentos da malha como origens reconhecíveis, agrupados por rua.
  ///
  /// Só os pares que a planta desenha entram — a estrutura já responde
  /// "quais avenidas cruzam esta rua?", sem que a UI precise oferecer
  /// combinação inexistente.
  ///
  /// As chaves saem em ordem natural (`Rua 2` antes de `Rua 10`) e as
  /// avenidas em ordem alfabética. Isso é ordenação de apresentação sobre
  /// um campo **já estruturado** — não é extrair estrutura de um rótulo.
  Future<Map<String, List<Crossing>>> crossingsByRua() async {
    final crossings = await _catalogo.allCruzamentos();

    final grouped = <String, List<Crossing>>{};
    for (final crossing in crossings) {
      grouped.putIfAbsent(crossing.rua, () => []).add(crossing);
    }
    for (final list in grouped.values) {
      list.sort((a, b) => a.avenida.compareTo(b.avenida));
    }

    final ruas = grouped.keys.toList()..sort(compareViaNames);
    return {for (final rua in ruas) rua: grouped[rua]!};
  }

  /// Cruzamento de [rua] com [avenida], ou `null` quando esse par não
  /// existe na planta.
  ///
  /// `null` é resposta legítima e obrigatória: `Rua 11 × Avenida A` não é
  /// um cruzamento da ABCasa, e nenhum nó é fabricado para atendê-lo.
  Future<Crossing?> crossingOf({
    required String rua,
    required String avenida,
  }) async {
    final crossings = await _catalogo.allCruzamentos();
    for (final crossing in crossings) {
      if (crossing.rua == rua && crossing.avenida == avenida) return crossing;
    }
    return null;
  }

  /// POIs que **podem** ser origem: os que têm nó roteável.
  ///
  /// POI catalog-only (parte da zona pública, cuja circulação a planta não
  /// desenha) fica fora da lista em vez de ser oferecido e recusado
  /// depois. A recusa amigável continua existindo em
  /// `NavigationSessionController.selectOrigin`, para o caso de o lugar
  /// chegar por outro caminho.
  Future<List<Place>> listRoutableOriginPois() async {
    final pois = await listPois();
    final routable = <Place>[];
    for (final poi in pois) {
      if (await routableNodeIdOfPoi(poi.technicalId) != null) {
        routable.add(poi);
      }
    }
    return routable;
  }

  /// Nó navegável que representa [place] como **origem** ("onde você
  /// está"). `null` quando o lugar não tem um ponto navegável próprio.
  ///
  /// Fonte única desta resolução — usada tanto pela seleção (para recusar
  /// amigavelmente na hora) quanto por `RecommendedRouteService` (para
  /// montar a busca). Duas implementações separadas poderiam divergir.
  ///
  /// - **referência de ponto** e **cruzamento**: o `technicalId` **já é** o
  ///   id do nó;
  /// - **POI/banheiro**: o nó roteável, quando existe;
  /// - **expositor**: `null` de propósito. Um expositor não é um ponto —
  ///   tem até 7 lados na base atual —, e escolher um deles aqui seria
  ///   adivinhar de qual lado o visitante está. Quem escolhe é ele, em
  ///   `approachPointsOfExpositor`.
  Future<String?> originNodeIdOf(Place place) async {
    return switch (place.type) {
      PlaceType.referencePoint || PlaceType.crossing => place.technicalId,
      PlaceType.poi || PlaceType.wc => routableNodeIdOfPoi(place.technicalId),
      PlaceType.expositor => null,
    };
  }

  /// Todos os nós de aproximação de um expositor — nunca escolhe um único
  /// destino antecipadamente. Delega a `CatalogoRepository`, que deriva a
  /// relação do grafo em vez de duplicá-la.
  Future<Set<String>> approachNodeIdsOfExpositor(String idExpositor) =>
      _catalogo.approachNodeIdsOf(idExpositor);

  /// `lado` cadastrado do ponto de aproximação [nodeId] — a fachada do
  /// stand voltada para a via, como "Norte (voltado para a Rua 7)" —, ou
  /// `null` quando o nó não é um ponto de aproximação.
  ///
  /// Metadado de **apresentação**: a frase final da rota o usa para dizer
  /// de que lado o stand fica. Vem do catálogo e não entra no grafo de
  /// roteamento.
  Future<String?> approachFacadeOf(String nodeId) async =>
      (await _catalogo.referenciaOf(nodeId))?.lado;

  /// Nó roteável de um POI, ou `null` quando ele é apenas cadastral (sem
  /// representação na malha navegável).
  Future<String?> routableNodeIdOfPoi(String idPoi) =>
      _catalogo.routableNodeIdOfPoi(idPoi);

  Place _placeOfExpositor(ExpositorCatalogRow row) => Place(
    id: 'expositor:${row.idExpositor}',
    type: PlaceType.expositor,
    displayName: row.nome,
    subtitle: row.categoria,
    technicalId: row.idExpositor,
    locationLabel: _blankToNull(row.referenciaProxima),
  );

  Place _placeOfPoi(PoiCatalogRow row) {
    final isWc = row.modeloWc != null;
    return Place(
      id: '${isWc ? 'wc' : 'poi'}:${row.idPoi}',
      type: isWc ? PlaceType.wc : PlaceType.poi,
      displayName: row.nomeCurto ?? row.nome,
      subtitle: row.zona,
      technicalId: row.idPoi,
      locationLabel: poiLocationLabel(rua: row.rua, avenida: row.avenida),
    );
  }

  Place _placeOfReferencia(
    ReferenciaPontoRow row,
    Map<String, String> nomesPorExpositor,
  ) => Place(
    id: 'referencia:${row.idNo}',
    type: PlaceType.referencePoint,
    displayName: row.rotuloApp,
    subtitle: row.idExpositor == null
        ? null
        : nomesPorExpositor[row.idExpositor],
    technicalId: row.idNo,
  );
}

/// Endereço legível de um POI a partir dos campos cadastrais `rua` e
/// `avenida` (F5.2), exatamente como o cadastro os traz — inclusive quando
/// um POI ocupa várias vias ("Rua 15, Rua 14 · Avenida H, Avenida I").
/// Nada é inferido da geometria. `null` quando os dois estão vazios.
String? poiLocationLabel({String? rua, String? avenida}) {
  final parts = [rua, avenida]
      .map(_blankToNull)
      .whereType<String>()
      .toList();
  return parts.isEmpty ? null : parts.join(' · ');
}

String? _blankToNull(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Compara nomes de via em ordem natural: `Rua 2` antes de `Rua 10`.
///
/// Presentacional. Compara o prefixo textual e, quando ele é igual, o
/// sufixo numérico como número. Sem número reconhecível de um dos lados,
/// cai na comparação textual — nunca lança e nunca descarta a via.
int compareViaNames(String a, String b) {
  final numberA = _trailingNumber(a);
  final numberB = _trailingNumber(b);
  if (numberA == null || numberB == null) return a.compareTo(b);

  final prefixComparison = numberA.prefix.compareTo(numberB.prefix);
  if (prefixComparison != 0) return prefixComparison;
  return numberA.value.compareTo(numberB.value);
}

class _TrailingNumber {
  final String prefix;
  final int value;
  const _TrailingNumber(this.prefix, this.value);
}

_TrailingNumber? _trailingNumber(String value) {
  final match = RegExp(r'^(.*?)(\d+)$').firstMatch(value.trim());
  if (match == null) return null;
  return _TrailingNumber(match.group(1)!, int.parse(match.group(2)!));
}
