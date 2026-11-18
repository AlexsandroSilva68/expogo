import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show ImageProvider;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/app_constants.dart';
import '../data/base_espacial/base_espacial_importer.dart';
import '../data/base_espacial/base_espacial_loader.dart';
import '../data/db/app_database.dart';
import '../data/package/active_revision.dart';
import '../data/package/package_source.dart';
import '../data/package/package_store.dart';
import '../data/package/spatial_package.dart';
import '../data/repositories/catalogo_repository.dart';
import '../data/repositories/graph_repository.dart';
import '../data/repositories/place_catalog.dart';
import '../data/account/buyer_account.dart';
import '../data/api/api_client.dart';
import '../data/metrics/metrics_queue.dart';
import '../data/sync/edition_catalog.dart';
import '../data/sync/package_server_client.dart';
import '../data/sync/package_updater.dart';
import '../domain/catalog/place.dart';
import '../domain/graph/graph_node.dart';
import '../domain/graph/navigable_graph.dart';
import '../domain/instructions/route_checkpoint.dart';
import '../domain/map/map_frame.dart';
import '../domain/routing/blocked_passage.dart';
import '../domain/spatial/spatial_coordinate_transform.dart';
import 'checkpoint_session.dart';
import 'navigation_session_status.dart';
import 'recommended_route.dart';
import 'recommended_route_service.dart';
import 'route_request_status.dart';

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
///   -> abre o pacote espacial (manifesto + integridade dos arquivos e da
///      planta; ADR-F53-001, Fase 2) — divergência cai em `error`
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
    this.routeService = const RecommendedRouteService(),
    this.packageSource = const BundledPackageSource(),
    PackageServerClient? updateClient,
    ApiClient? apiClient,
  })  : _openDatabase = openDatabase ?? _defaultOpenDatabase,
        _updateClient = updateClient ?? _environmentClient(),
        apiClient = apiClient ?? _environmentApi();

  /// Cliente JSON da API do backend (catálogo, feed, conta, métricas), ou
  /// `null` (sem servidor configurado: o app funciona só com os dados
  /// locais).
  final ApiClient? apiClient;

  static ApiClient? _environmentApi() {
    try {
      final config = PackageServerConfig.fromEnvironment();
      return config == null ? null : ApiClient(config);
    } on ArgumentError {
      return null;
    }
  }

  /// Conta do comprador (sessão `mobile`), para curtir, comentar e enviar
  /// métricas. Ler o feed, navegar e o Minha Feira não exigem conta.
  late final BuyerAccount account = BuyerAccount(apiClient);

  /// Fila de métricas (configurada pelo app depois do boot; `null` nos
  /// testes sem arquivo e sem servidor).
  MetricsQueue? metrics;

  /// Registra um evento de métrica do expositor [place] na edição ativa e
  /// tenta enviar o que estiver pendente (só com conta). Nunca lança.
  void recordMetric(MetricKind kind, Place place,
      {String? publicationId, String? journeyId}) {
    final queue = metrics;
    final edition = activeEditionId;
    if (queue == null || edition == null || place.type != PlaceType.expositor) return;
    unawaited(() async {
      await queue.record(kind, editionId: edition, exhibitorCode: place.technicalId,
          publicationId: publicationId, journeyId: journeyId);
      await queue.flush();
    }());
  }

  EditionPreference? _preference;

  /// Último catálogo de edições conhecido (pode vir do arquivo local,
  /// offline), ou `null`.
  EditionCatalog? get catalog => _preference?.catalog;

  /// Edição escolhida manualmente pelo comprador (`null` = segue a padrão).
  String? get manualEditionId => _preference?.manualId;

  /// A edição que o app deve usar (escolhida, senão a padrão do catálogo,
  /// senão a ativa). Diferente de [activeEditionId] enquanto a troca espera
  /// o pacote completo dela, que é ativado no próximo boot seguro.
  String? get targetEditionId =>
      _activeRevision == null ? null : _preference?.targetEdition(_activeRevision!.editionId) ??
          _activeRevision!.editionId;

  String? get activeEditionId => _activeRevision?.editionId;

  /// Nome da edição ativa, pelo manifesto do pacote em uso.
  String? get activeEditionName => _package?.manifest.nomeEdicao;

  /// Escolhe a edição ([editionId] `null` = seguir a padrão do catálogo).
  /// A troca nunca acontece no meio do uso: o pacote da edição é baixado,
  /// validado e ativado no próximo boot seguro. Os dados do visitante da
  /// edição anterior ficam guardados.
  Future<void> chooseEdition(String? editionId) async {
    final pref = _preference;
    if (pref == null) return;
    pref.manualId = editionId;
    await pref.save();
    _packageUpdater = null;
    notifyListeners();
    final store = _packageStore;
    final active = _activeRevision;
    if (store != null && active != null) {
      _startUpdateCheck(store, active, appliedPending: false, refreshCatalog: false);
    }
  }

  /// Cliente da consulta pública de pacotes (Fase 8), ou `null`
  /// (sincronização desligada: só a revisão local). Em produção vem do
  /// endereço do build (`EXPOGO_SYNC_URL`); testes injetam o seu.
  final PackageServerClient? _updateClient;

  static PackageServerClient? _environmentClient() {
    try {
      final config = PackageServerConfig.fromEnvironment();
      return config == null ? null : PackageServerClient(config);
    } on ArgumentError catch (e) {
      debugPrint('ExpoGo: sincronização desligada, endereço recusado: $e');
      return null;
    }
  }

  PackageUpdater? _packageUpdater;

  /// Atualização dos dados da feira (Fase 8), para a indicação discreta;
  /// `null` com a sincronização desligada ou antes do boot.
  PackageUpdater? get packageUpdater => _packageUpdater;

  /// Origem do pacote espacial (manifesto, planta e regras locais). Hoje o
  /// pacote embutido no APK; os CSVs da importação continuam com [loader].
  final PackageSource packageSource;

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

  /// Orquestra catálogo -> roteador -> instruções (Fase 4.4). O algoritmo
  /// continua no domínio; este controller só pede o resultado e guarda o
  /// estado da requisição.
  final RecommendedRouteService routeService;

  NavigationSessionStatus _status = NavigationSessionStatus.idle;
  NavigationSessionStatus get status => _status;

  NavigableGraph? _graph;
  NavigableGraph? get graph => _graph;

  SpatialCoordinateTransform? _spatialTransform;

  /// Transformação de eixo da base carregada, reconstruída do `maxImageY`
  /// persistido na importação — o mapa (M3) a usa para voltar à coordenada
  /// da planta. Só leitura; `null` fora de `ready`, junto com [graph].
  SpatialCoordinateTransform? get spatialTransform => _spatialTransform;

  SpatialPackage? _package;

  /// Pacote espacial aberto e conferido no boot; `null` fora de `ready`.
  SpatialPackage? get spatialPackage => _package;

  MapFrame? _mapFrame;

  /// Referencial do mapa: o quadro da planta declarado no manifesto com a
  /// transformação da base. Criado uma vez por boot (a mesma instância
  /// enquanto a base não muda). `null` fora de `ready`.
  MapFrame? get mapFrame => _mapFrame;

  /// Imagem da planta, da origem do pacote; `null` quando a planta não está
  /// no pacote (o mapa desenha só o traçado) ou fora de `ready`.
  ImageProvider? get mapPlan => _package?.planImage;

  ActiveRevision? _activeRevision;

  /// A revisão **efetivamente ativa**: o registro relido do `expogo.db`
  /// depois do boot (ADR-F53-001, Fase 3). [spatialPackage] é o pacote
  /// validado; esta é a revisão que o banco derivado contém. `null` fora de
  /// `ready`.
  ActiveRevision? get activeRevision => _activeRevision;

  /// Regras locais do pacote: pontos cujo lado do stand não é afirmado.
  Set<String> get standSideUnverifiedNodeIds =>
      _package?.standSideUnverifiedNodeIds ?? const {};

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

  /// Lugar escolhido como origem ("onde você está") — um lado de
  /// expositor, um cruzamento ou um POI roteável. Ver [selectOrigin].
  Place? get origin => _origin;

  Place? _destination;

  /// Lugar escolhido como destino. Ver [selectDestination].
  Place? get destination => _destination;

  /// Se origem e destino já foram escolhidos — a Fase 4.3 só habilita
  /// "Continuar" quando os dois existem.
  bool get hasOriginAndDestination => _origin != null && _destination != null;

  RouteRequestStatus _routeStatus = RouteRequestStatus.idle;

  /// Estado do cálculo da rota recomendada (Fase 4.4).
  RouteRequestStatus get routeStatus => _routeStatus;

  RecommendedRouteFound? _route;

  /// Rota recomendada, quando [routeStatus] é `ready`.
  RecommendedRouteFound? get route => _route;

  RecommendedRouteUnavailableReason? _routeUnavailableReason;

  /// Motivo **categórico** de não haver rota, quando [routeStatus] é
  /// `unavailable`. A UI traduz para texto amigável; nunca há mensagem
  /// interna do domínio aqui.
  RecommendedRouteUnavailableReason? get routeUnavailableReason =>
      _routeUnavailableReason;

  Object? _routeError;

  /// Falha inesperada do cálculo, para diagnóstico. **Não** é exibida ao
  /// usuário: `routeStatus == error` já basta para a UI mostrar a mensagem
  /// genérica e oferecer nova tentativa.
  Object? get routeError => _routeError;

  CheckpointSession? _checkpointSession;

  /// Progresso da navegação por checkpoints (Fase 4.5), quando iniciada.
  ///
  /// `null` enquanto o usuário não começou a seguir a rota — e de novo
  /// `null` sempre que a rota é invalidada: uma sessão pertence a **uma**
  /// rota, nunca sobrevive à troca de origem, destino ou recálculo.
  CheckpointSession? get checkpointSession => _checkpointSession;

  /// Identidade da requisição de rota corrente.
  ///
  /// Existe porque [RouteRequestStatus] é estado de **apresentação** e não
  /// serve para dizer se uma operação assíncrona ainda é válida: um cálculo
  /// já lançado continua vivo depois de `await`, mesmo que a origem ou o
  /// destino tenham mudado no meio. Cada cálculo captura o valor atual e só
  /// publica resultado se ele ainda for o corrente — qualquer mudança de
  /// seleção ou novo cálculo incrementa o contador e torna os anteriores
  /// obsoletos.
  int _routeRequestGeneration = 0;

  /// Identidade da **seleção de viagem** corrente (origem/destino).
  ///
  /// Responsabilidade distinta de [_routeRequestGeneration], e por isso um
  /// contador separado: aquele diz se um *cálculo de rota* em voo ainda é
  /// válido; este diz se uma *seleção* em voo ainda é válida. Misturar os
  /// dois faria um recálculo de rota descartar uma seleção legítima que
  /// ainda estava resolvendo, e vice-versa.
  ///
  /// Existe porque [selectOrigin] e [selectDestination] são assíncronos:
  /// resolver a roteabilidade de um POI é uma consulta ao catálogo, e
  /// depois desse `await` o mundo pode ter mudado. Sem este token havia
  /// uma janela real:
  ///
  /// ```
  /// selectOrigin(POI A)   -> começa, fica pendente no catálogo
  /// selectOrigin(B)       -> conclui e publica B
  /// (resolução de A volta) -> publicava A por cima de B
  /// ```
  ///
  /// e a mesma janela permitia a uma seleção pendente **ressuscitar** uma
  /// viagem já encerrada por [finishNavigation], ou zerar (via
  /// `_resetRouteState`) uma rota que pertencia a uma seleção mais nova.
  ///
  /// Cada seleção captura o valor no início e só publica se ele ainda for
  /// o corrente. Toda seleção nova e todo encerramento de viagem
  /// incrementam o contador.
  int _selectionGeneration = 0;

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
      // Pacote espacial: manifesto e integridade, antes de qualquer
      // gravação. Só leitura; uma divergência interrompe o boot.
      final embedded = await _openPackage(packageSource);

      final database = _database ??= await _openDatabase();
      final repository = GraphRepository(database);
      const revisions = ActiveRevisionStore();
      final store = _storeFor(database);
      await store?.cleanStaging();
      var active = await revisions.read(database);
      final preference = _preferenceFor(database);
      await preference?.load();
      _preference = preference;
      // Edição que o app deve usar: a escolhida, senão a padrão do último
      // catálogo, senão a ativa (ou, no primeiro boot, a embutida).
      final target = preference?.targetEdition(
              active?.editionId ?? embedded.manifest.editionId) ??
          active?.editionId ??
          embedded.manifest.editionId;

      // 1. Pacote preparado: ativado só aqui, no boot, sem rota nem sessão
      //    de checkpoints em memória. Falhou? Fica registrado em `falhas/`
      //    e o boot segue com a revisão anterior, intacta (transação).
      final pending = await store?.pendingHash();
      var appliedPending = false;
      if (store != null && pending != null && _route == null && _checkpointSession == null) {
        if (active?.packageHash == pending) {
          // Encerrado depois do commit e antes de retirar a marca.
          await store.clearPending();
        } else {
          try {
            final source = store.sourceFor(pending) ??
                (throw const SpatialPackageException(['pacote preparado ausente']));
            final prepared = await _openPackage(source);
            if (prepared.packageHash != pending) {
              throw const SpatialPackageException(['pacote preparado divergente da marca']);
            }
            decideActivation(active, prepared.revision, switchTo: target);
            await _retainActive(store, active, embedded);
            active = await _apply(database, repository, prepared,
                BaseEspacialLoader(source: source), switchTo: target);
            await store.clearPending();
            appliedPending = true;
          } catch (e) {
            await store.failPending(pending, e);
            active = await revisions.read(database);
          }
        }
      }

      // 2. Revisão em uso: o pacote embutido, se ele puder ser (ou já for)
      //    a revisão ativa; senão (APK mais antigo que a revisão ativa, ou
      //    divergente), a cópia completa guardada da revisão ativa. Nunca
      //    uma revisão antiga por cima de uma mais nova; sem cópia, erro
      //    controlado.
      SpatialPackage package;
      // 1b. Troca de edição pedida e ainda não feita: a cópia guardada
      //     mais nova da edição escolhida, ou o pacote embutido, se for
      //     dela. Sem nenhum dos dois, a edição ativa continua até o pacote
      //     da escolhida ser baixado e validado.
      if (active != null && active.editionId != target && store != null) {
        final storedHash = await store.latestStoredOf(target);
        final useEmbedded = embedded.manifest.editionId == target;
        if (storedHash != null || useEmbedded) {
          var source = storedHash == null ? null : store.sourceFor(storedHash);
          var candidate = source == null ? null : await _openPackage(source);
          if (useEmbedded &&
              (candidate == null ||
                  embedded.revision.packageVersion > candidate.revision.packageVersion)) {
            candidate = embedded;
            source = null;
          }
          await _retainActive(store, active, embedded);
          active = await _apply(database, repository, candidate!,
              source == null ? loader : BaseEspacialLoader(source: source),
              switchTo: target);
          appliedPending = true;
        }
      }
      try {
        final decision = decideActivation(active, embedded.revision);
        if (decision == RevisionDecision.upgrade && store != null) {
          await _retainActive(store, active, embedded);
        }
        active = await _apply(database, repository, embedded, loader);
        package = embedded;
      } on ActiveRevisionConflict {
        final source = active == null ? null : store?.sourceFor(active.packageHash);
        if (source == null) rethrow;
        final stored = await _openPackage(source);
        if (stored.revision != active) rethrow;
        active = await _apply(database, repository, stored, BaseEspacialLoader(source: source));
        package = stored;
      }

      // 3. A revisão embutida em uso fica guardada: continua recuperável
      //    depois de o APK que a trouxe ser substituído.
      if (store != null &&
          identical(package, embedded) &&
          store.sourceFor(embedded.packageHash) == null) {
        await store.retain(
          packageSource,
          appVersionCode: AppConstants.versionCode,
          supportedSchema: AppDatabase.schemaVersion,
        );
      }

      final graph = await repository.loadGraph();
      if (graph.nodes.isEmpty) {
        throw StateError(
          'Grafo carregado está vazio mesmo após a importação — o boot não '
          'pode prosseguir com um grafo vazio.',
        );
      }

      // Sem eixo de reflexão persistido não há como voltar à coordenada da
      // planta; um valor padrão deslocaria o mapa inteiro sem erro visível.
      final maxImageY = await repository.readMaxImageY();
      if (maxImageY == null) {
        throw StateError(
          'maxImageY ausente no banco — a base não pode ser projetada na '
          'planta.',
        );
      }

      _graph = graph;
      _spatialTransform = SpatialCoordinateTransform(maxImageY: maxImageY);
      _package = package;
      _activeRevision = active;
      _packageStore = store;
      _mapFrame = package.frameFor(_spatialTransform!);
      // Fila de métricas e conta do comprador (app real, banco em arquivo;
      // os testes com banco em memória ficam sem elas).
      if (metrics == null && _preference != null) {
        metrics = MetricsQueue(opener: MetricsQueue.defaultOpen, api: apiClient, account: account);
        account.addListener(() => unawaited(metrics?.flush()));
        unawaited(account.restore());
      }
      _status = NavigationSessionStatus.ready;
      _startUpdateCheck(store, active, appliedPending: appliedPending);
    } catch (e) {
      _graph = null;
      _spatialTransform = null;
      _package = null;
      _activeRevision = null;
      _mapFrame = null;
      _error = e;
      _status = NavigationSessionStatus.error;
    }

    notifyListeners();
  }

  /// Sincronização (Fase 8): depois do boot pronto, em segundo plano, sem
  /// bloquear a navegação. Só **prepara** a revisão publicada; a ativação
  /// continua sendo a do próximo boot seguro, acima.
  void _startUpdateCheck(
    PackageStore? store,
    ActiveRevision active, {
    required bool appliedPending,
    bool refreshCatalog = true,
  }) {
    final client = _updateClient;
    if (store == null || client == null) return;
    // Alvo pelo último catálogo conhecido (guardado, vale offline).
    final target = targetEditionId ?? active.editionId;
    final updater = _packageUpdater ??= PackageUpdater(
      client: client,
      store: store,
      editionId: target,
      allowEditionChange: target != active.editionId,
      appVersionCode: AppConstants.versionCode,
      supportedSchema: AppDatabase.schemaVersion,
      initialState:
          appliedPending ? PackageUpdateState.applied : PackageUpdateState.idle,
    );
    // `check` não lança (falha vira estado); o `catchError` é a última defesa.
    final running = updater.check(active).catchError((Object e) {
      debugPrint('ExpoGo: verificação de atualização falhou: $e');
      return PackageUpdateOutcome.invalid;
    });
    unawaited(running);
    if (refreshCatalog && apiClient != null) {
      // Catálogo novo em paralelo; se ele mudar a edição-alvo (padrão nova,
      // ou a escolhida deixou de ser publicada), outra verificação começa
      // depois desta terminar. Guardado em [_catalogWork] para quem precisa
      // esperar essa gravação terminar ([backgroundWork]).
      unawaited(_catalogWork = () async {
        await refreshEditionCatalog();
        final next = targetEditionId ?? active.editionId;
        if (next == target) return;
        await running;
        if (!identical(_packageUpdater, updater)) return;
        _packageUpdater = null;
        _startUpdateCheck(store, active, appliedPending: false, refreshCatalog: false);
        notifyListeners();
      }());
    }
  }

  /// A consulta do catálogo em segundo plano (e a verificação que ela
  /// possa ter disparado ao mudar a edição-alvo), se houver.
  Future<void>? _catalogWork;

  /// Termina quando o trabalho de catálogo em segundo plano terminar,
  /// inclusive a gravação de `expogo_edicao.json`. Para quem vai encerrar o
  /// controller e apagar ou fechar os arquivos dele (testes).
  @visibleForTesting
  Future<void> backgroundWork() async => await _catalogWork;

  /// Consulta o catálogo de edições (`GET /api/v1/edicoes`) e o guarda
  /// para uso offline. Sem servidor, ou offline, fica o último conhecido.
  Future<void> refreshEditionCatalog() async {
    final api = apiClient;
    final pref = _preference;
    if (api == null || pref == null) return;
    try {
      pref.catalog = await EditionCatalog.fetch(api);
      await pref.save();
      notifyListeners();
    } on ApiException catch (e) {
      debugPrint('ExpoGo: catálogo de edições indisponível: ${e.message}');
    } on FormatException catch (e) {
      debugPrint('ExpoGo: catálogo de edições recusado: ${e.message}');
    }
  }

  static EditionPreference? _preferenceFor(Database database) {
    final path = database.path;
    if (path.isEmpty || path == inMemoryDatabasePath || path.startsWith('file::memory:')) {
      return null;
    }
    return EditionPreference(p.join(p.dirname(path), 'expogo_edicao.json'));
  }

  /// Tenta o boot de novo, a partir do estado de erro (ou de qualquer
  /// outro). Reaproveita a conexão já aberta, se houver.
  Future<void> retry() => initialize();

  PackageStore? _packageStore;

  /// Armazém dos pacotes completos (ao lado do `expogo.db`). `null` com
  /// banco em memória, ou antes do boot.
  PackageStore? get packageStore => _packageStore;

  /// Onde ficam os pacotes guardados: ao lado do banco espacial. Banco em
  /// memória (alguns testes) não tem armazém.
  static PackageStore? _storeFor(Database database) {
    final path = database.path;
    if (path.isEmpty || path == inMemoryDatabasePath || path.startsWith('file::memory:')) {
      return null;
    }
    return PackageStore(p.join(p.dirname(path), 'expogo_pacotes'));
  }

  /// Abre e confere um pacote (integridade e compatibilidade) e recusa outra
  /// edição (nesta fase há uma só).
  static Future<SpatialPackage> _openPackage(PackageSource source) async {
    final package = await SpatialPackage.open(
      source,
      appVersionCode: AppConstants.versionCode,
      supportedSchema: AppDatabase.schemaVersion,
    );
    // Mais de uma edição pode existir (app do comprador): a coerência entre
    // a edição do pacote e a ativa é decidida em `decideActivation`, que só
    // aceita outra edição na troca explícita.
    return package;
  }

  /// Antes de substituir a revisão [active], garante uma cópia completa
  /// dela no armazém, quando ela é a embutida (a única que pode sumir com o
  /// APK). Uma revisão vinda do armazém já está lá.
  Future<void> _retainActive(
    PackageStore store,
    ActiveRevision? active,
    SpatialPackage embedded,
  ) async {
    if (active == null || store.sourceFor(active.packageHash) != null) return;
    if (active == embedded.revision) {
      await store.retain(
        packageSource,
        appVersionCode: AppConstants.versionCode,
        supportedSchema: AppDatabase.schemaVersion,
      );
    }
  }

  /// Torna [package] a revisão ativa: decisão, importação dos dados (se os
  /// CSVs mudaram) e registro, **na mesma transação**; só o registro (sem
  /// reimportar) se os CSVs são os mesmos; nada se a revisão já é a ativa.
  /// Devolve o registro relido, que precisa ser o do pacote.
  Future<ActiveRevision> _apply(
    Database database,
    GraphRepository repository,
    SpatialPackage package,
    BaseEspacialLoader packageLoader, {
    String? switchTo,
  }) async {
    const revisions = ActiveRevisionStore();
    final candidate = package.revision;
    final decision =
        decideActivation(await revisions.read(database), candidate, switchTo: switchTo);

    // Compara o conteúdo dos CSVs do pacote com o que está persistido — não
    // apenas se *alguma* importação já aconteceu. `storedFingerprint ==
    // null` cobre "nunca importado" e "importado antes desta chave existir".
    final currentFingerprint = await packageLoader.computeAssetsFingerprint();
    final storedFingerprint = await repository.readDatasetFingerprint();
    if (storedFingerprint != currentFingerprint) {
      final load = await packageLoader.loadFromAssets();
      if (!load.isValid) {
        throw BaseEspacialImportException(
          'Base espacial reprovada na validação — boot abortado antes de '
          'gravar qualquer dado.\n${load.report.format()}',
        );
      }
      await BaseEspacialImporter(database).import(
        load,
        datasetFingerprint: currentFingerprint,
        revision: candidate,
      );
    } else if (decision != RevisionDecision.unchanged) {
      await database.transaction((txn) => revisions.write(txn, candidate));
    }
    final active = await revisions.read(database);
    if (active != candidate) {
      throw StateError('registro da revisão ativa ($active) diferente do '
          'pacote ativado ($candidate)');
    }
    return active!;
  }

  /// Define a origem ("onde você está") — sempre uma escolha explícita do
  /// usuário sobre um lugar reconhecível, nunca uma coordenada livre nem
  /// uma posição inferida por GPS/sensor/pedômetro (CLAUDE.md §9/§13).
  ///
  /// Aceita as três formas que a Fase 4.6A.1 oferece na tela "Onde você
  /// está?":
  ///
  /// - **ponto de referência** (um lado próprio de um expositor);
  /// - **cruzamento** de rua com avenida;
  /// - **POI roteável**.
  ///
  /// Um **expositor** é recusado com [ArgumentError]: ele não é um ponto —
  /// na base atual chega a ter 7 lados — e escolher um deles aqui seria
  /// adivinhar de onde o visitante está olhando. A tela pede o lado antes
  /// de chamar este método, então receber um expositor é erro de
  /// programação, não estado de interface.
  ///
  /// Um **POI catalog-only** é recusado com [PlaceNotRoutableException],
  /// exatamente como no destino: nenhum nó é fabricado para contornar a
  /// ausência. A tela traduz isso numa mensagem amigável.
  ///
  /// Assíncrono por simetria com [selectDestination] e pelo mesmo motivo
  /// dele: resolver a roteabilidade de um POI é uma consulta ao catálogo.
  /// Por ser assíncrono, carrega a proteção de obsolescência descrita em
  /// [_selectionGeneration] — uma resolução tardia nunca publica origem.
  Future<void> selectOrigin(Place place) async {
    if (place.type == PlaceType.expositor) {
      throw ArgumentError.value(
        place,
        'place',
        'origem precisa ser um ponto: escolha um lado do expositor, um '
            'cruzamento ou um POI roteável',
      );
    }

    // Tira o ticket **depois** do guarda de erro de programação (um
    // expositor aqui é bug, não intenção do usuário) e **antes** de
    // qualquer `await`.
    final generation = ++_selectionGeneration;

    if (place.type == PlaceType.poi || place.type == PlaceType.wc) {
      final catalog = placeCatalog;
      if (catalog == null) {
        throw StateError('selectOrigin chamado antes do boot abrir o banco');
      }
      final nodeId = await catalog.originNodeIdOf(place);
      // Obsoleta: outra seleção aconteceu, ou a viagem foi encerrada,
      // enquanto esta resolvia. Descarta em silêncio — sem publicar, sem
      // zerar a rota da seleção mais nova e sem `notifyListeners()`, que
      // reconstruiria a UI sem nenhuma mudança de estado.
      if (generation != _selectionGeneration) return;
      if (nodeId == null) {
        throw PlaceNotRoutableException(place);
      }
    }

    _origin = place;
    // Trocar a origem invalida uma rota já calculada: exibir a anterior
    // seria mostrar um caminho que não parte mais de onde o usuário está.
    _resetRouteState();
    notifyListeners();
  }

  /// Define o destino. Expositor e ponto de referência são sempre
  /// aceitos — a escolha do melhor ponto de aproximação de um expositor
  /// continua fora desta fase, é responsabilidade do
  /// `MulticriteriaRouter` (Fase 4.4). POI e banheiro só são aceitos
  /// quando têm nó roteável; sem ele, lança [PlaceNotRoutableException]
  /// em vez de fabricar um nó ou promover o lugar silenciosamente.
  ///
  /// Carrega a mesma proteção de obsolescência de [selectOrigin] (ver
  /// [_selectionGeneration]): a janela entre o `await` do catálogo e a
  /// publicação é idêntica nos dois.
  Future<void> selectDestination(Place place) async {
    final generation = ++_selectionGeneration;

    if (place.type == PlaceType.poi || place.type == PlaceType.wc) {
      final catalog = placeCatalog;
      if (catalog == null) {
        throw StateError(
          'selectDestination chamado antes do boot abrir o banco',
        );
      }
      final nodeId = await catalog.routableNodeIdOfPoi(place.technicalId);
      // Mesma regra da origem: resolução vencida é descartada em silêncio.
      if (generation != _selectionGeneration) return;
      if (nodeId == null) {
        throw PlaceNotRoutableException(place);
      }
    }
    _destination = place;
    // Mesmo motivo da origem: a rota anterior era para outro destino.
    _resetRouteState();
    notifyListeners();
  }

  /// Calcula a rota recomendada entre a origem e o destino já escolhidos.
  ///
  /// Orquestração pura: delega a resolução dos nós candidatos, o
  /// roteamento multicritério e a geração das instruções a
  /// [routeService] — nenhuma parte do algoritmo vive aqui.
  ///
  /// Duas proteções distintas, de propósito:
  ///
  /// - **disparo concorrente**: um pedido enquanto outro está em andamento
  ///   é ignorado;
  /// - **resultado obsoleto**: cada cálculo carrega sua própria identidade
  ///   ([_routeRequestGeneration]) e, depois do `await`, só publica se ela
  ///   ainda for a corrente. Vale igualmente para o caminho de sucesso e o
  ///   de erro — uma falha tardia de requisição vencida também não
  ///   sobrescreve nada.
  ///
  /// Exige origem, destino e boot concluído — a UI só oferece esta ação
  /// depois disso, então a ausência é erro de programação, não estado de
  /// interface.
  Future<void> calculateRoute() async {
    if (_routeStatus == RouteRequestStatus.calculating) return;

    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) {
      throw StateError('calculateRoute exige origem e destino já selecionados');
    }

    final graph = _graph;
    final catalog = placeCatalog;
    if (graph == null || catalog == null) {
      throw StateError('calculateRoute exige o boot da base concluído');
    }

    final generation = ++_routeRequestGeneration;

    _routeStatus = RouteRequestStatus.calculating;
    _route = null;
    _routeUnavailableReason = null;
    _routeError = null;
    // Um recálculo (inclusive por retry) sempre produz uma rota nova: o
    // progresso da anterior não pode sobreviver a ela.
    _checkpointSession = null;
    notifyListeners();

    try {
      final result = await routeService.plan(
        graph: graph,
        catalog: catalog,
        origin: origin,
        destination: destination,
        unverifiedStandSideNodeIds: standSideUnverifiedNodeIds,
      );
      // A seleção pode ter mudado — ou outro cálculo pode ter começado —
      // enquanto este esperava. Publicar aqui seria mostrar uma rota que
      // já não corresponde ao que o usuário escolheu.
      if (generation != _routeRequestGeneration) return;

      switch (result) {
        case RecommendedRouteFound():
          _route = result;
          _routeStatus = RouteRequestStatus.ready;
        case RecommendedRouteUnavailable(:final reason):
          _routeUnavailableReason = reason;
          _routeStatus = RouteRequestStatus.unavailable;
      }
    } catch (e) {
      // Mesma checagem no caminho de erro: uma falha tardia de requisição
      // vencida não pode derrubar o resultado da requisição atual.
      if (generation != _routeRequestGeneration) return;
      _routeError = e;
      _routeStatus = RouteRequestStatus.error;
    }

    notifyListeners();
  }

  /// Inicia — ou retoma — a navegação por checkpoints da rota atual.
  ///
  /// Exige uma rota pronta; sem ela não há o que navegar. Se já existe uma
  /// sessão para esta rota, ela é **mantida**, para que sair e voltar à
  /// tela de navegação não jogue o progresso fora. Uma sessão nova começa
  /// sempre na origem, com nada confirmado.
  void startNavigation() {
    // Lê pelos getters (mesmo valor dos campos em produção) para que um
    // controller de teste possa fornecer uma rota pronta sem banco e ainda
    // assim exercitar esta lógica de verdade.
    final current = route;
    if (current == null || routeStatus != RouteRequestStatus.ready) return;
    if (_checkpointSession != null) return;

    _checkpointSession = CheckpointSession.start(current);
    _blockedEdges.clear();
    _blockedPassages.clear();
    _journeyId = newUuid();
    recordMetric(MetricKind.navegacaoIniciada, current.destination, journeyId: _journeyId);
    notifyListeners();
  }

  // ------------------------------------------- recálculo durante a viagem

  final Set<String> _blockedEdges = {};
  final List<BlockedPassage> _blockedPassages = [];
  String? _journeyId;
  bool _rerouting = false;

  /// Trechos que o comprador informou como bloqueados **nesta jornada**:
  /// só afetam o cálculo dele, nunca o grafo certificado.
  Set<String> get blockedEdges => Set.unmodifiable(_blockedEdges);

  /// Os bloqueios informados pela ajuda (via ou trecho, com o motivo),
  /// para a apresentação. As arestas deles estão em [blockedEdges].
  List<BlockedPassage> get blockedPassages => List.unmodifiable(_blockedPassages);

  /// Identificador da jornada de navegação em curso (métricas).
  String? get journeyId => _journeyId;

  bool get rerouting => _rerouting;

  /// O lugar que representa o último checkpoint confirmado (a posição
  /// lógica), para recalcular a partir dele.
  Place? get logicalPositionPlace {
    final node = _checkpointSession?.logicalPosition.node;
    if (node == null) return null;
    return Place(
      id: 'no:${node.id}',
      type: node.type == GraphNodeType.crossing ? PlaceType.crossing : PlaceType.referencePoint,
      displayName: node.name,
      technicalId: node.id,
    );
  }

  /// Recalcula a rota até o **mesmo destino** durante a navegação:
  ///
  /// - [newOrigin]: "Corrigir minha localização" (um ponto navegável que o
  ///   comprador escolheu); sem ele, parte do último checkpoint confirmado;
  /// - [block]/[unblock]: trechos (ids de aresta) a excluir ou devolver ao
  ///   cálculo desta jornada;
  /// - [passage]: um bloqueio informado pela ajuda (via ou trecho). As
  ///   arestas dele entram em [block], e ele fica guardado para a
  ///   apresentação só se a nova rota for encontrada.
  ///
  /// A rota e o progresso atuais só são trocados se a nova rota for
  /// encontrada; sem rota, erro ou outro recálculo em andamento, **nada**
  /// muda (os bloqueios pedidos também são desfeitos) e o resultado diz o
  /// motivo. Sem GPS nem sensores: a origem é sempre uma escolha do
  /// comprador.
  Future<RecommendedRouteResult?> reroute({
    Place? newOrigin,
    Set<String> block = const {},
    Set<String> unblock = const {},
    BlockedPassage? passage,
  }) async {
    final current = _route;
    final session = _checkpointSession;
    final graph = _graph;
    final catalog = placeCatalog;
    if (current == null || session == null || graph == null || catalog == null || _rerouting) {
      return null;
    }
    final origin = newOrigin ?? logicalPositionPlace;
    if (origin == null) return null;
    final blocked = {..._blockedEdges, ...block, ...?passage?.edgeIds}
      ..removeAll(unblock);
    _rerouting = true;
    notifyListeners();
    RecommendedRouteResult result;
    try {
      final filtered = withoutEdges(graph, blocked);
      result = await routeService.plan(
        graph: filtered,
        catalog: catalog,
        origin: origin,
        destination: current.destination,
        unverifiedStandSideNodeIds: standSideUnverifiedNodeIds,
      );
    } catch (e) {
      result = const RecommendedRouteUnavailable(
          RecommendedRouteUnavailableReason.noRouteFound);
    } finally {
      _rerouting = false;
    }
    // A viagem pode ter sido encerrada enquanto o cálculo corria.
    if (!identical(_checkpointSession, session) || !identical(_route, current)) {
      notifyListeners();
      return null;
    }
    if (result is RecommendedRouteFound) {
      _blockedEdges
        ..clear()
        ..addAll(blocked);
      if (passage != null) _blockedPassages.add(passage);
      _blockedPassages.removeWhere((p) => !p.edgeIds.every(blocked.contains));
      _origin = origin;
      _route = result;
      _routeStatus = RouteRequestStatus.ready;
      _checkpointSession = CheckpointSession.start(result);
      // Mesma jornada: o destino não mudou.
    }
    notifyListeners();
    return result;
  }

  /// Confirma que o usuário alcançou [checkpoint] — o "Cheguei aqui".
  ///
  /// Avança exatamente uma etapa, e só se [checkpoint] for **a instância**
  /// do checkpoint pendente da sessão corrente (ver
  /// `CheckpointSession.confirm`). Um checkpoint de uma rota anterior não
  /// autoriza nada, mesmo tendo o mesmo índice; e um segundo toque
  /// repetido, que carrega o checkpoint já confirmado, é ignorado sem
  /// debounce por tempo. Nunca pula checkpoint e nunca avança além da
  /// chegada.
  void confirmCheckpoint(RouteCheckpoint checkpoint) {
    final session = _checkpointSession;
    if (session == null) return;

    final advanced = session.confirm(checkpoint);
    if (advanced == null) return;

    _checkpointSession = advanced;
    if (advanced.hasArrived && !session.hasArrived) {
      // Confirmação do comprador no checkpoint final — nunca prova de
      // presença física no estande.
      recordMetric(MetricKind.chegadaConfirmada, advanced.route.destination,
          journeyId: _journeyId);
    }
    notifyListeners();
  }

  /// Volta uma etapa da navegação. Não passa da origem; voltando da
  /// chegada, a sessão deixa de estar em estado de chegada.
  void goBackOneCheckpoint() {
    final session = _checkpointSession;
    if (session == null) return;

    final previous = session.goBack();
    if (previous == null) return;

    _checkpointSession = previous;
    notifyListeners();
  }

  /// Encerra a viagem atual por inteiro — o "Finalizar navegação" da tela
  /// de chegada.
  ///
  /// ## Por que existe uma API explícita, e não só `Navigator.pop()`
  ///
  /// O problema é real e foi observado no aparelho: ao chegar ao destino, a
  /// sessão continuava concluída, a rota continuava `ready` e origem e
  /// destino continuavam escolhidos. Sair das telas com `pop` devolvia o
  /// usuário à rota recomendada de uma viagem **já terminada**, cujo
  /// "Iniciar navegação" reaproveitava a sessão concluída — abrindo
  /// direto na tela de chegada, como se ele tivesse acabado de andar tudo
  /// outra vez. Pilha de navegação e estado de viagem são coisas
  /// diferentes; limpar só a pilha não limpa o estado.
  ///
  /// ## Pós-condição
  ///
  /// Depois desta chamada: nenhuma sessão de checkpoints, nenhuma rota
  /// pronta, nenhum motivo/erro de rota pendente e nenhuma origem ou
  /// destino escolhidos. `hasOriginAndDestination` volta a `false`, então
  /// nada consegue reiniciar a viagem anterior por acidente e a próxima
  /// começa limpa.
  ///
  /// O boot **não** é desfeito: banco, grafo e catálogo continuam
  /// carregados. Finalizar uma viagem não é reiniciar o app.
  void finishNavigation() {
    // Invalida seleção **e** cálculo em voo, que são coisas diferentes:
    // sem o primeiro, uma resolução de POI pendente voltaria depois e
    // republicaria origem/destino de uma viagem já encerrada — o estado
    // "ressuscitaria" sem nenhum toque do usuário.
    _selectionGeneration++;
    _origin = null;
    _destination = null;
    _blockedEdges.clear();
    _blockedPassages.clear();
    _journeyId = null;
    // Incrementa a geração de rota junto: um cálculo em voo da viagem
    // encerrada não pode aterrissar depois e deixar uma rota "pronta" sem
    // origem nem destino.
    _resetRouteState();
    notifyListeners();
  }

  /// Zera o estado de rota **e** invalida qualquer cálculo pendente: o
  /// incremento da geração é o que impede um resultado em voo de aterrissar
  /// sobre a nova seleção.
  ///
  /// Também descarta a sessão de checkpoints: progresso da rota anterior
  /// nunca pode aparecer sobre uma rota nova (Fase 4.5).
  ///
  /// **Não** toca em [_selectionGeneration]: este método é chamado também
  /// por [calculateRoute], e um recálculo não deve invalidar uma seleção
  /// que ainda está resolvendo. As duas proteções permanecem
  /// independentes de propósito.
  void _resetRouteState() {
    _routeRequestGeneration++;
    _routeStatus = RouteRequestStatus.idle;
    _route = null;
    _routeUnavailableReason = null;
    _routeError = null;
    _checkpointSession = null;
  }
}
