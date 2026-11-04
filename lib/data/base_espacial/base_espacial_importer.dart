import 'package:sqflite/sqflite.dart';

import '../../domain/graph/graph_edge.dart';
import '../../domain/graph/graph_edge_type.dart';
import '../../domain/graph/graph_node.dart';
import '../package/active_revision.dart';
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

  /// Pontos de traçado físico gravados (M3.2.3A). Zero na base atual.
  final int edgeGeometryPointsInserted;

  /// Catálogo de apresentação. Zero quando não foi carregado.
  final int expositoresInserted;
  final int poisInserted;
  final int referenciasInserted;

  const BaseEspacialImportResult({
    required this.nodesInserted,
    required this.edgesInserted,
    required this.maxImageY,
    this.edgeGeometryPointsInserted = 0,
    this.expositoresInserted = 0,
    this.poisInserted = 0,
    this.referenciasInserted = 0,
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
  ///
  /// [datasetFingerprint], quando informado, é gravado em
  /// `base_metadata[GraphRepository.datasetFingerprintKey]` **dentro da
  /// mesma transação** — se qualquer parte da importação falhar, o
  /// fingerprint também não é gravado, então o banco nunca fica marcado
  /// como correspondente a um dataset que não terminou de entrar.
  /// Opcional para não obrigar chamadores que não usam freshness (testes
  /// das Fases 1–3 que só precisam do grafo importado) a fornecer um.
  ///
  /// [revision], quando informada, é o registro da revisão ativa do pacote
  /// (ADR-F53-001, Fase 3), gravado **na mesma transação**: uma falha em
  /// qualquer ponto não deixa nem os dados nem o registro pela metade.
  Future<BaseEspacialImportResult> import(
    BaseEspacialLoadResult load, {
    String? datasetFingerprint,
    ActiveRevision? revision,
  }) async {
    if (!load.isValid) {
      final buffer = StringBuffer()
        ..writeln('Base espacial reprovada na validação — nada foi gravado. '
            'Corrija a fonte e importe de novo.')
        ..writeln(load.report.format());

      // Falhas de catálogo precisam aparecer com o mesmo destaque das
      // estruturais: uma divergência de `modelo_wc` entre a fonte canônica
      // e a projeção do grafo é motivo para reprovar, nunca para escolher
      // silenciosamente um dos dois.
      final cross = load.modeloWcCrossCheck;
      if (cross != null && !cross.isOk) {
        buffer.writeln('-- Divergência de modelo_wc (pois.csv × nos.csv) --');
        for (final divergence in cross.divergences) {
          buffer.writeln('  $divergence');
        }
      }
      if (load.referenciasComNoInexistente.isNotEmpty) {
        buffer.writeln('-- referencias_ponto com id_no inexistente --');
        buffer.writeln('  ${load.referenciasComNoInexistente.join(", ")}');
      }
      if (load.expositoresSemNo.isNotEmpty) {
        buffer.writeln('-- expositores do catálogo sem nó no grafo --');
        buffer.writeln('  ${load.expositoresSemNo.join(", ")}');
      }
      if (load.expositoresForaDoCatalogo.isNotEmpty) {
        buffer.writeln('-- id_expositor em nós, ausente do catálogo --');
        buffer.writeln('  ${load.expositoresForaDoCatalogo.join(", ")}');
      }
      if (load.edgeGeometryComArestaInexistente.isNotEmpty) {
        buffer.writeln('-- arestas_geometria com id_aresta inexistente --');
        buffer.writeln(
            '  ${load.edgeGeometryComArestaInexistente.join(", ")}');
      }

      throw BaseEspacialImportException(buffer.toString());
    }

    final transform = load.transform;

    await _db.transaction((txn) async {
      // Limpa as tabelas derivadas antes de inserir — necessário para uma
      // REimportação sobre um banco já populado (fingerprint mudou, mesma
      // `schemaVersion`: `AppDatabase.onUpgrade` não dispara, então nada
      // mais recria o schema). Um INSERT simples colidiria com as PKs de
      // uma importação anterior; um REPLACE por id deixaria para trás
      // linhas de ids removidos na regeneração — os ids da base **não são
      // estáveis** entre edições (já observado numa fase anterior do
      // projeto). Mesma estratégia de "recriação controlada" de
      // `AppDatabase._recreateDerivedSchema` (decisão D4), só que
      // disparada por mudança de conteúdo em vez de schemaVersion. Ordem
      // inversa das FKs; não mexe nas tabelas legadas do `CorridorSeeder`
      // (`expositores`/`categorias`/`expositor_categorias`), que este
      // importador nunca escreve. Sem custo relevante numa primeira
      // importação: `DELETE` em tabela vazia é imediato.
      await txn.delete('catalogo_referencias');
      await txn.delete('catalogo_pois');
      await txn.delete('catalogo_expositores');
      await txn.delete('edge_geometry');
      await txn.delete('edges');
      await txn.delete('nodes');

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

      // Traçado físico (M3.2.3A): convertido de imagem para domínio **aqui**,
      // uma vez, pela mesma transformação dos nós — o banco só guarda
      // domínio. Vazio na base atual.
      if (load.edgeGeometry.isNotEmpty) {
        final batch = txn.batch();
        for (final entry in load.edgeGeometry.entries) {
          for (final point in entry.value) {
            batch.insert('edge_geometry', {
              'edge_id': entry.key,
              'seq': point.ordem,
              'x': point.imageX,
              'y': transform.toDomainY(point.imageY),
            });
          }
        }
        await batch.commit(noResult: true);
      }

      // Catálogo de apresentação, na mesma transação: ou tudo entra, ou
      // nada entra.
      if (load.expositores.isNotEmpty) {
        final batch = txn.batch();
        for (final row in load.expositores) {
          batch.insert('catalogo_expositores', {
            'id_expositor': row.idExpositor,
            'nome': row.nome,
            'categoria': row.categoria,
            'regiao': row.regiao,
            'referencia_proxima': row.referenciaProxima,
          });
        }
        await batch.commit(noResult: true);
      }

      if (load.pois.isNotEmpty) {
        final batch = txn.batch();
        for (final row in load.pois) {
          batch.insert('catalogo_pois', {
            'id_poi': row.idPoi,
            'nome': row.nome,
            'nome_curto': row.nomeCurto,
            'tipo_funcional': row.tipoFuncional,
            'zona': row.zona,
            'modelo_wc': row.modeloWc,
            'via_acesso': row.viaAcesso,
            'rua': row.rua,
            'avenida': row.avenida,
          });
        }
        await batch.commit(noResult: true);
      }

      if (load.referencias.isNotEmpty) {
        final batch = txn.batch();
        for (final row in load.referencias) {
          batch.insert('catalogo_referencias', {
            'id_no': row.idNo,
            'id_ponto': row.idPonto,
            'id_expositor': row.idExpositor,
            'via': row.via,
            'lado': row.lado,
            'rotulo_app': row.rotuloApp,
          });
        }
        await batch.commit(noResult: true);
      }

      await txn.insert(
        'base_metadata',
        {
          'chave': GraphRepository.maxImageYKey,
          'valor': transform.maxImageY.toString(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      if (datasetFingerprint != null) {
        await txn.insert(
          'base_metadata',
          {
            'chave': GraphRepository.datasetFingerprintKey,
            'valor': datasetFingerprint,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      if (revision != null) {
        await const ActiveRevisionStore().write(txn, revision);
      }
    });

    return BaseEspacialImportResult(
      nodesInserted: load.nodes.length,
      edgesInserted: load.edges.length,
      maxImageY: transform.maxImageY,
      edgeGeometryPointsInserted: load.edgeGeometry.values
          .fold(0, (sum, points) => sum + points.length),
      expositoresInserted: load.expositores.length,
      poisInserted: load.pois.length,
      referenciasInserted: load.referencias.length,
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
      // Campos estruturados de via: seguem para o domínio junto do nó, e
      // continuam também nas colunas de `nodes` (que a persistência já
      // gravava). Nenhuma das duas cópias é derivada de rótulo.
      rua: row.rua,
      avenida: row.avenida,
    );
  }

  static GraphEdge toGraphEdge(BaseEspacialEdgeRow row) {
    return GraphEdge(
      id: row.id,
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
