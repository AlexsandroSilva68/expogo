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

  /// POIs cadastrais como lugares — inclui banheiros ([PlaceType.wc],
  /// quando `modeloWc` está preenchido) e POIs comuns ([PlaceType.poi]).
  /// Alguns não têm nó roteável (ver [routableNodeIdOfPoi]); ainda assim
  /// entram nesta listagem cadastral.
  Future<List<Place>> listPois() async {
    final rows = await _catalogo.allPois();
    return rows.map(_placeOfPoi).toList();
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

  /// Todos os nós de aproximação de um expositor — nunca escolhe um único
  /// destino antecipadamente. Delega a `CatalogoRepository`, que deriva a
  /// relação do grafo em vez de duplicá-la.
  Future<Set<String>> approachNodeIdsOfExpositor(String idExpositor) =>
      _catalogo.approachNodeIdsOf(idExpositor);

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
  );

  Place _placeOfPoi(PoiCatalogRow row) {
    final isWc = row.modeloWc != null;
    return Place(
      id: '${isWc ? 'wc' : 'poi'}:${row.idPoi}',
      type: isWc ? PlaceType.wc : PlaceType.poi,
      displayName: row.nomeCurto ?? row.nome,
      subtitle: row.zona,
      technicalId: row.idPoi,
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
