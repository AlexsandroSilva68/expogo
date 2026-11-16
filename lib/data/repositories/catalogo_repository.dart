import 'package:sqflite/sqflite.dart';

import '../../domain/catalog/crossing.dart';
import '../../domain/graph/graph_node.dart';
import '../base_espacial/catalogo_rows.dart';

/// Leitura do catálogo de apresentação persistido (expositores, POIs e
/// referências de ponto).
///
/// Serve à futura camada de apresentação: busca, nomes amigáveis e seleção
/// de origem/destino. **Nada aqui participa do roteamento** — o grafo
/// continua sendo lido pelo `GraphRepository`, e não existe segunda
/// representação navegável.
///
/// Devolve os mesmos tipos usados na importação
/// (`ExpositorCatalogRow`/`PoiCatalogRow`/`ReferenciaPontoRow`), que são
/// registros de catálogo, não entidades de grafo.
class CatalogoRepository {
  final Database _db;

  const CatalogoRepository(this._db);

  Future<List<ExpositorCatalogRow>> allExpositores() async {
    final rows = await _db.query('catalogo_expositores', orderBy: 'nome');
    return rows.map(_expositorFromRow).toList();
  }

  Future<ExpositorCatalogRow?> expositorById(String idExpositor) async {
    final rows = await _db.query(
      'catalogo_expositores',
      where: 'id_expositor = ?',
      whereArgs: [idExpositor],
    );
    return rows.isEmpty ? null : _expositorFromRow(rows.first);
  }

  /// Todos os nós de aproximação de um expositor.
  ///
  /// **Derivado do grafo** (`nodes.id_expositor`), nunca de uma lista
  /// persistida no catálogo: duplicar essa relação criaria uma segunda
  /// verdade que pode divergir do grafo.
  ///
  /// É exatamente o conjunto que a Fase 4 entrega ao roteador como
  /// `destinationIds` — o usuário escolhe o expositor, e o
  /// `MulticriteriaRouter` decide globalmente qual ponto usar.
  Future<Set<String>> approachNodeIdsOf(String idExpositor) async {
    final rows = await _db.query(
      'nodes',
      columns: ['id'],
      where: 'id_expositor = ?',
      whereArgs: [idExpositor],
    );
    return {for (final row in rows) row['id'] as String};
  }

  Future<List<PoiCatalogRow>> allPois() async {
    final rows = await _db.query('catalogo_pois', orderBy: 'nome');
    return rows.map(_poiFromRow).toList();
  }

  Future<PoiCatalogRow?> poiById(String idPoi) async {
    final rows = await _db.query(
      'catalogo_pois',
      where: 'id_poi = ?',
      whereArgs: [idPoi],
    );
    return rows.isEmpty ? null : _poiFromRow(rows.first);
  }

  /// Nó do grafo correspondente a um POI do catálogo, ou `null` quando o
  /// POI **não é roteável**.
  ///
  /// Nem todo POI cadastrado tem representação na malha: parte deles fica
  /// na zona pública, cuja circulação a planta disponível não desenha. A
  /// distinção é explícita — quem chama precisa tratar o `null`, em vez de
  /// receber um destino inexistente.
  /// Coordenadas (x, y de imagem) dos nós de POI e banheiro, por `id_poi`
  /// (o sufixo do id do nó: `W|WC001` → `WC001`), numa consulta só. Usado
  /// para reconhecer módulos gêmeos no mesmo ponto.
  Future<Map<String, (double, double)>> poiNodeCoordinates() async {
    final rows = await _db.query(
      'nodes',
      columns: ['id', 'x', 'y'],
      where: "tipo IN ('pointOfInterest', 'poiWc')",
    );
    return {
      for (final row in rows)
        (row['id'] as String).split('|').last: (
          (row['x'] as num).toDouble(),
          (row['y'] as num).toDouble(),
        ),
    };
  }

  Future<String?> routableNodeIdOfPoi(String idPoi) async {
    final rows = await _db.query(
      'nodes',
      columns: ['id'],
      where: "id = ? OR id LIKE ?",
      whereArgs: [idPoi, '%|$idPoi'],
    );
    return rows.isEmpty ? null : rows.first['id'] as String;
  }

  /// Todas as referências de ponto — as 885 linhas de
  /// `referencias_ponto.csv`, para uma futura listagem de origens
  /// reconhecíveis (Fase 4.2).
  Future<List<ReferenciaPontoRow>> allReferencias() async {
    final rows = await _db.query('catalogo_referencias', orderBy: 'id_ponto');
    return rows.map(_referenciaFromRow).toList();
  }

  /// Rótulo humano de um nó de aproximação, para a seleção de origem.
  Future<ReferenciaPontoRow?> referenciaOf(String idNo) async {
    final rows = await _db.query(
      'catalogo_referencias',
      where: 'id_no = ?',
      whereArgs: [idNo],
    );
    return rows.isEmpty ? null : _referenciaFromRow(rows.first);
  }

  Future<List<ReferenciaPontoRow>> referenciasOfExpositor(
    String idExpositor,
  ) async {
    final rows = await _db.query(
      'catalogo_referencias',
      where: 'id_expositor = ?',
      whereArgs: [idExpositor],
      orderBy: 'id_ponto',
    );
    return rows.map(_referenciaFromRow).toList();
  }

  /// Todos os cruzamentos da malha, lidos dos **campos estruturados** dos
  /// nós (`nodes.rua`/`nodes.avenida`), nunca do rótulo.
  ///
  /// Lê de `nodes` pelo mesmo motivo de [approachNodeIdsOf]: a relação já
  /// existe no grafo e duplicá-la no catálogo criaria uma segunda verdade.
  /// Continua sendo leitura de apresentação — nada aqui participa do
  /// roteamento.
  ///
  /// Um cruzamento sem `rua` ou sem `avenida` preenchida é ignorado em vez
  /// de ganhar texto inventado. Na base atual há 166 nós CRUZAMENTO: os
  /// 164 cruzamentos reais têm os dois campos; os 2 nós de circulação da
  /// passagem NIX/CLEAN (F5.1B.1) só têm `rua` e não são oferecidos.
  Future<List<Crossing>> allCruzamentos() async {
    final rows = await _db.query(
      'nodes',
      columns: ['id', 'rua', 'avenida'],
      where: 'tipo = ?',
      whereArgs: [GraphNodeType.crossing.name],
    );
    return [
      for (final row in rows)
        if (row['rua'] != null && row['avenida'] != null)
          Crossing(
            nodeId: row['id'] as String,
            rua: row['rua'] as String,
            avenida: row['avenida'] as String,
          ),
    ];
  }

  Future<int> countReferencias() async =>
      Sqflite.firstIntValue(
        await _db.rawQuery('SELECT COUNT(*) FROM catalogo_referencias'),
      ) ??
      0;

  static ExpositorCatalogRow _expositorFromRow(Map<String, Object?> row) =>
      ExpositorCatalogRow(
        idExpositor: row['id_expositor'] as String,
        nome: row['nome'] as String,
        categoria: row['categoria'] as String?,
        regiao: row['regiao'] as String?,
        referenciaProxima: row['referencia_proxima'] as String?,
      );

  static PoiCatalogRow _poiFromRow(Map<String, Object?> row) => PoiCatalogRow(
        idPoi: row['id_poi'] as String,
        nome: row['nome'] as String,
        nomeCurto: row['nome_curto'] as String?,
        tipoFuncional: row['tipo_funcional'] as String?,
        zona: row['zona'] as String?,
        modeloWc: row['modelo_wc'] as String?,
        viaAcesso: row['via_acesso'] as String?,
        rua: row['rua'] as String?,
        avenida: row['avenida'] as String?,
      );

  static ReferenciaPontoRow _referenciaFromRow(Map<String, Object?> row) =>
      ReferenciaPontoRow(
        idNo: row['id_no'] as String,
        idPonto: row['id_ponto'] as String,
        idExpositor: row['id_expositor'] as String?,
        via: row['via'] as String?,
        lado: row['lado'] as String?,
        rotuloApp: row['rotulo_app'] as String,
      );
}
