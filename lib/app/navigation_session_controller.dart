import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../data/base_espacial/base_espacial_importer.dart';
import '../data/base_espacial/base_espacial_loader.dart';
import '../data/db/app_database.dart';
import '../data/repositories/catalogo_repository.dart';
import '../data/repositories/graph_repository.dart';
import '../data/repositories/place_catalog.dart';
import '../domain/catalog/place.dart';
import '../domain/graph/navigable_graph.dart';
import 'navigation_session_status.dart';

/// Lançada por [NavigationSessionController.selectDestination] quando o
/// lugar escolhido não tem nó roteável (POI/banheiro catalog-only).
/// Nenhum nó é fabricado para contornar isso — a Fase 4.2 já preserva essa
/// distinção em `PlaceCatalog.routableNodeIdOfPoi`.
class PlaceNotRoutableException implements Exception {
  final Place place;

  const PlaceNotRoutableException(this.place);

  @override
  String toString() =>
      'PlaceNotRoutableException: "${place.id}" não tem nó roteável';
}

/// Fundação do boot do ExpoGo: garante que a base espacial real esteja
/// importada e o grafo carregado, sem bloquear `runApp()`.
///
/// Esta é a **única** responsabilidade desta fase (4.1). O controller ainda
/// não sabe nada sobre origem, destino, `RoutePlan`, instruções ou
/// checkpoints — essas dependências entram junto da fase que efetivamente
/// as consome (`CLAUDE.md` §25, trabalho incremental). Injetar
/// `CatalogoRepository`/`MulticriteriaRouter`/etc. agora seria dependência
/// sem uso.
///
/// `ChangeNotifier` puro — Flutter já traz o necessário
/// (`ListenableBuilder`) para a UI observar o estado sem nenhum pacote de
/// gerenciamento de estado novo.
///
/// ## Fluxo
///
/// ```
/// initialize()
///   -> status = loading (notifica)
///   -> abre o banco (uma vez; reaproveitado em retry)
///   -> fingerprint dos assets atuais == fingerprint persistido?
///        sim -> pula a importação (nunca reimporta à toa)
///        não -> BaseEspacialLoader.loadFromAssets() + valida + importa
///               (grava o novo fingerprint na mesma transação)
///   -> carrega o grafo (GraphRepository.loadGraph())
///   -> grafo vazio? -> error
///   -> status = ready (notifica)
/// ```
///
/// ## Por que fingerprint, não `readMaxImageY() != null`
///
/// `maxImageY` só prova que *alguma* base real foi importada alguma vez —
/// não que é a base *hoje* empacotada no app. Um app atualizado com CSVs
/// regenerados, sem bump de `AppDatabase.schemaVersion`, continuaria
/// servindo silenciosamente o dataset antigo sob esse critério. O
/// fingerprint SHA-256 do conteúdo dos CSVs
/// (`BaseEspacialLoader.computeAssetsFingerprint`) resolve isso: `maxImageY`
/// continua com significado exclusivamente espacial.
///
/// Qualquer exceção em qualquer etapa cai em `error` — nunca em um `ready`
/// parcial, nunca em fallback para a fixture antiga.
class NavigationSessionController extends ChangeNotifier {
  NavigationSessionController({
    Future<Database> Function()? openDatabase,
    this.loader = const BaseEspacialLoader(),
  }) : _openDatabase = openDatabase ?? _defaultOpenDatabase;

  /// Como abrir o banco de produção — caminho real do dispositivo via
  /// `getDatabasesPath()`. Testes injetam um banco isolado (arquivo
  /// temporário, nunca `inMemoryDatabasePath` compartilhado) por
  /// `openDatabase`.
  static Future<Database> _defaultOpenDatabase() async {
    final dbPath = p.join(await getDatabasesPath(), 'expogo.db');
    return AppDatabase.open(dbPath);
  }

  final Future<Database> Function() _openDatabase;

  /// Carrega e valida os CSVs da base espacial. Injetável para testes que
  /// precisam de um resultado controlado sem depender do asset bundle real.
  final BaseEspacialLoader loader;

  NavigationSessionStatus _status = NavigationSessionStatus.idle;
  NavigationSessionStatus get status => _status;

  NavigableGraph? _graph;
  NavigableGraph? get graph => _graph;

  /// Conexão aberta durante o boot, reaproveitada por fases futuras — para
  /// que elas não precisem reabrir o banco nem recriar o controller a cada
  /// tela.
  Database? get database => _database;
  Database? _database;

  /// Projeção de apresentação do catálogo (Fase 4.2). `null` só antes de
  /// [initialize] abrir a conexão pela primeira vez — derivada de
  /// [database], nunca guardada como segundo estado que pudesse divergir
  /// dele.
  PlaceCatalog? get placeCatalog {
    final database = _database;
    return database == null ? null : PlaceCatalog(CatalogoRepository(database));
  }

  Place? _origin;

  /// Ponto de referência escolhido como origem ("onde você está"). Sempre
  /// [PlaceType.referencePoint] — ver [selectOrigin].
  Place? get origin => _origin;

  Place? _destination;

  /// Lugar escolhido como destino. Ver [selectDestination].
  Place? get destination => _destination;

  /// Se origem e destino já foram escolhidos — a Fase 4.3 só habilita
  /// "Continuar" quando os dois existem.
  bool get hasOriginAndDestination => _origin != null && _destination != null;

  Object? _error;
  Object? get error => _error;

  /// Versão textual de [error], pronta para exibição — evita a UI conhecer
  /// os tipos de exceção internos (`BaseEspacialImportException` etc.).
  String? get errorMessage => _error?.toString();

  /// Executa o boot. Idempotente: se o banco já tem a base real importada,
  /// não reimporta — só reabre a conexão (se ainda não aberta) e recarrega
  /// o grafo.
  Future<void> initialize() async {
    _status = NavigationSessionStatus.loading;
    _error = null;
    notifyListeners();

    try {
      final database = _database ??= await _openDatabase();
      final repository = GraphRepository(database);

      // Compara o conteúdo dos CSVs hoje empacotados com o que está
      // persistido — não apenas se *alguma* importação já aconteceu.
      // `storedFingerprint == null` cobre tanto "nunca importado" quanto
      // "importado antes desta chave existir" (banco legado, com ou sem
      // `maxImageY`): os dois casos precisam reimportar.
      final currentFingerprint = await loader.computeAssetsFingerprint();
      final storedFingerprint = await repository.readDatasetFingerprint();
      final alreadyImported = storedFingerprint == currentFingerprint;

      if (!alreadyImported) {
        final load = await loader.loadFromAssets();
        if (!load.isValid) {
          throw BaseEspacialImportException(
            'Base espacial reprovada na validação — boot abortado antes de '
            'gravar qualquer dado.\n${load.report.format()}',
          );
        }
        await BaseEspacialImporter(database)
            .import(load, datasetFingerprint: currentFingerprint);
      }

      final graph = await repository.loadGraph();
      if (graph.nodes.isEmpty) {
        throw StateError(
          'Grafo carregado está vazio mesmo após a importação — o boot não '
          'pode prosseguir com um grafo vazio.',
        );
      }

      _graph = graph;
      _status = NavigationSessionStatus.ready;
    } catch (e) {
      _graph = null;
      _error = e;
      _status = NavigationSessionStatus.error;
    }

    notifyListeners();
  }

  /// Tenta o boot de novo, a partir do estado de erro (ou de qualquer
  /// outro). Reaproveita a conexão já aberta, se houver.
  Future<void> retry() => initialize();

  /// Define a origem ("onde você está"). Só aceita pontos de referência
  /// reconhecíveis do catálogo (Fase 4.2) — nunca uma coordenada livre
  /// nem uma posição inferida por GPS/sensor/pedômetro (CLAUDE.md §9/§13).
  /// A origem continua sendo sempre uma escolha explícita do usuário.
  void selectOrigin(Place place) {
    if (place.type != PlaceType.referencePoint) {
      throw ArgumentError.value(
        place,
        'place',
        'origem precisa ser um Place do tipo referencePoint',
      );
    }
    _origin = place;
    notifyListeners();
  }

  /// Define o destino. Expositor e ponto de referência são sempre
  /// aceitos — a escolha do melhor ponto de aproximação de um expositor
  /// continua fora desta fase, é responsabilidade do
  /// `MulticriteriaRouter` (Fase 4.4). POI e banheiro só são aceitos
  /// quando têm nó roteável; sem ele, lança [PlaceNotRoutableException]
  /// em vez de fabricar um nó ou promover o lugar silenciosamente.
  Future<void> selectDestination(Place place) async {
    if (place.type == PlaceType.poi || place.type == PlaceType.wc) {
      final catalog = placeCatalog;
      if (catalog == null) {
        throw StateError(
          'selectDestination chamado antes do boot abrir o banco',
        );
      }
      final nodeId = await catalog.routableNodeIdOfPoi(place.technicalId);
      if (nodeId == null) {
        throw PlaceNotRoutableException(place);
      }
    }
    _destination = place;
    notifyListeners();
  }
}
