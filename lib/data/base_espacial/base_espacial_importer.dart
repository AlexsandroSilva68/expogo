import 'package:sqflite/sqflite.dart';

import '../../domain/graph/graph_edge.dart';
import '../../domain/graph/graph_edge_type.dart';
import '../../domain/graph/graph_node.dart';
import '../repositories/graph_repository.dart';
import 'base_espacial_loader.dart';
import 'base_espacial_rows.dart';
import 'base_espacial_types.dart';

/// Erro de importação da base espacial.
///
/// Importar uma base que não passou na validação estrutural é sempre um
/// erro: nada é gravado pela metade, e o banco **nunca** é recriado como
/// "conserto" automático.
class BaseEspacialImportException implements Exception {
  final String message;

  const BaseEspacialImportException(this.message);

  @override
  String toString() => 'BaseEspacialImportException: $message';
}

/// Quantidades efetivamente gravadas, para conferência contra o esperado.
class BaseEspacialImportResult {
  final int nodesInserted;
  final int edgesInserted;
  final double maxImageY;

  const BaseEspacialImportResult({
    required this.nodesInserted,
    required this.edgesInserted,
    required this.maxImageY,
  });
}

/// Grava no SQLite a base espacial já carregada e validada pela Fase 1.
///
/// Traduz os DTOs de importação (`BaseEspacialNodeRow`/`BaseEspacialEdgeRow`)
/// para os tipos de domínio (`GraphNode`/`GraphEdge`) e persiste. Depois
/// disso os DTOs não são mais usados: quem lê o grafo é o
/// [GraphRepository], que devolve `NavigableGraph` — não existe uma segunda
/// representação paralela do grafo.
///
/// A conversão do eixo Y acontece **aqui**, na fronteira: o banco guarda
/// apenas a coordenada de domínio (+y para cima), e o `maxImageY` vai para
/// os metadados, de onde a volta para coordenada de imagem é recuperável
/// (decisão D1).
class BaseEspacialImporter {
  final Database _db;

  const BaseEspacialImporter(this._db);

  /// Importa [load] dentro de uma única transação.
  ///
  /// Lança [BaseEspacialImportException] se a base não estiver válida —
  /// sem gravar nada. Como tudo corre em uma transação, uma falha no meio
  /// da gravação também não deixa o banco pela metade.
  Future<BaseEspacialImportResult> import(BaseEspacialLoadResult load) async {
    if (!load.isValid) {
      throw BaseEspacialImportException(
        'Base espacial reprovada na validação estrutural — nada foi '
        'gravado. Corrija a fonte e importe de novo.\n'
        '${load.report.format()}',
      );
    }

    final transform = load.transform;

    await _db.transaction((txn) async {
      // Um batch para nós e outro para arestas, em vez de 3.226 `await`
      // individuais: cada `await` seria uma ida e volta ao SQLite.
      final nodeBatch = txn.batch();
      for (final row in load.nodes) {
        nodeBatch.insert(
          'nodes',
          GraphRepository.nodeToRow(
            toGraphNode(row, domainY: transform.toDomainY(row.imageY)),
            zona: row.zona,
            modeloWc: row.modeloWc,
            rua: row.rua,
            avenida: row.avenida,
            idExpositor: row.idExpositor,
            lado: row.lado,
          ),
        );
      }
      await nodeBatch.commit(noResult: true);

      final edgeBatch = txn.batch();
      for (final row in load.edges) {
        edgeBatch.insert('edges', GraphRepository.edgeToRow(toGraphEdge(row)));
      }
      await edgeBatch.commit(noResult: true);

      await txn.insert(
        'base_metadata',
        {
          'chave': GraphRepository.maxImageYKey,
          'valor': transform.maxImageY.toString(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });

    return BaseEspacialImportResult(
      nodesInserted: load.nodes.length,
      edgesInserted: load.edges.length,
      maxImageY: transform.maxImageY,
    );
  }

  /// Converte um DTO de nó em nó de domínio, já com a coordenada de
  /// domínio (+y para cima) — nunca a de imagem.
  static GraphNode toGraphNode(
    BaseEspacialNodeRow row, {
    required double domainY,
  }) {
    return GraphNode(
      id: row.id,
      name: row.rotulo,
      x: row.x,
      y: domainY,
      type: nodeTypeOf(row.tipo),
      wcLayout: WcLayout.fromCsv(row.modeloWc),
    );
  }

  static GraphEdge toGraphEdge(BaseEspacialEdgeRow row) {
    return GraphEdge(
      nodeAId: row.origemId,
      nodeBId: row.destinoId,
      weight: row.peso,
      type: edgeTypeOf(row.tipo),
      via: row.via,
      direction: directionOf(row.sentido),
    );
  }

  /// Mapeia o tipo do CSV para o tipo de domínio. A persistência apenas
  /// representa o tipo — o comportamento de cada um (por exemplo, POI como
  /// destino e não passagem) é decisão do roteador, na Fase 2.
  static GraphNodeType nodeTypeOf(BaseEspacialNodeType tipo) {
    return switch (tipo) {
      BaseEspacialNodeType.aproximacao => GraphNodeType.exhibitorAccess,
      BaseEspacialNodeType.cruzamento => GraphNodeType.crossing,
      BaseEspacialNodeType.poiWc => GraphNodeType.poiWc,
      BaseEspacialNodeType.poi => GraphNodeType.pointOfInterest,
      BaseEspacialNodeType.controle => GraphNodeType.accessControl,
    };
  }

  static GraphEdgeType edgeTypeOf(BaseEspacialEdgeType tipo) {
    return switch (tipo) {
      BaseEspacialEdgeType.acesso => GraphEdgeType.access,
      BaseEspacialEdgeType.corredor => GraphEdgeType.corridor,
      BaseEspacialEdgeType.acessoWc => GraphEdgeType.accessWc,
      BaseEspacialEdgeType.acessoPoi => GraphEdgeType.accessPoi,
      BaseEspacialEdgeType.portao => GraphEdgeType.gate,
    };
  }

  /// Converte a coluna `sentido` do CSV. Toda a base atual é
  /// `bidirecional`; um valor desconhecido é erro, nunca um padrão
  /// silencioso.
  static GraphEdgeDirection directionOf(String sentido) {
    return switch (sentido.toLowerCase()) {
      'bidirecional' => GraphEdgeDirection.bidirectional,
      'a_b' || 'origem_destino' => GraphEdgeDirection.aToB,
      'b_a' || 'destino_origem' => GraphEdgeDirection.bToA,
      _ => throw BaseEspacialImportException(
          'sentido desconhecido na base: "$sentido"',
        ),
    };
  }
}
