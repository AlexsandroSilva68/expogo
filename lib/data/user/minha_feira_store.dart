import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../core/fair_edition.dart';
import 'user_database_coordinator.dart';

/// Tipo de lugar guardado pelo visitante.
enum SavedPlaceKind { expositor, poi }

/// Lugar real da base guardado pelo visitante (favorito ou visita). Leva
/// uma cópia do nome/código/categoria para a lista não depender do banco da
/// base espacial — mas a identidade é sempre o id cadastral real.
@immutable
class SavedPlace {
  final SavedPlaceKind kind;

  /// Id cadastral (`EXP094`, `POI002`, `WC001`).
  final String id;
  final String name;
  final String? category;

  const SavedPlace({
    required this.kind,
    required this.id,
    required this.name,
    this.category,
  });

  @override
  bool operator ==(Object other) =>
      other is SavedPlace && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

/// Expositor na lista "Minhas visitas".
class VisitItem {
  final SavedPlace place;
  final bool visited;

  /// Posição gravada (coluna `ordem`). Serve para desfazer uma mudança de
  /// status devolvendo o item **exatamente** ao lugar de antes.
  final int order;

  const VisitItem({
    required this.place,
    required this.visited,
    this.order = 0,
  });
}

/// Registro de gasto. [expositor] é o expositor real quando o gasto foi
/// num stand; senão [description] é a categoria livre ("Alimentação").
class ExpenseItem {
  final int id;
  final String description;
  final SavedPlace? expositor;
  final int valueCents;
  final DateTime createdAt;

  const ExpenseItem({
    required this.id,
    required this.description,
    required this.expositor,
    required this.valueCents,
    required this.createdAt,
  });
}

/// Falha **esperada** de persistência em "Minha feira": a interface avisa o
/// visitante e segue. Erros de programação (argumento inválido, estado
/// impossível) não são desta família e não devem ser engolidos.
sealed class MinhaFeiraStoreException implements Exception {
  final Object? cause;

  const MinhaFeiraStoreException([this.cause]);
}

/// Gravação pedida quando o armazenamento pessoal não está disponível
/// (falhou ao abrir, ou já foi fechado). Nada foi gravado.
class MinhaFeiraUnavailableException extends MinhaFeiraStoreException {
  const MinhaFeiraUnavailableException([super.cause]);

  @override
  String toString() =>
      'MinhaFeiraUnavailableException: armazenamento pessoal indisponível'
      '${cause == null ? '' : ' ($cause)'}';
}

/// O banco recusou a gravação (disco, restrição, arquivo corrompido). Nada
/// foi gravado — a operação roda numa única instrução ou num lote — e o
/// estado em memória foi recarregado do banco.
class MinhaFeiraWriteException extends MinhaFeiraStoreException {
  const MinhaFeiraWriteException(Object super.cause);

  @override
  String toString() => 'MinhaFeiraWriteException: $cause';
}

/// A gravação **foi concluída** no banco, mas a leitura que atualiza o
/// estado em memória falhou. O dado está salvo; o que o store mostra é o
/// estado anterior (nunca um estado pela metade). Repetir a gravação
/// duplicaria a operação — a próxima atualização bem-sucedida traz o dado.
class MinhaFeiraRefreshException extends MinhaFeiraStoreException {
  const MinhaFeiraRefreshException(Object super.cause);

  @override
  String toString() => 'MinhaFeiraRefreshException: $cause';
}

/// Dados pessoais do visitante: favoritos, visitas planejadas, gastos e a
/// preferência de orientação por voz.
///
/// ## Separado da base espacial, de propósito
///
/// Fica num arquivo SQLite **próprio** (`expogo_usuario.db`), nunca no
/// banco da base espacial: aquele é derivado dos CSVs e é recriado inteiro a
/// cada mudança de esquema — guardar dado do usuário lá seria perdê-lo. E
/// nada aqui participa de rota, grafo ou checkpoint.
///
/// ## Gravações
///
/// Toda gravação passa por uma **fila única** ([_write]): uma de cada vez,
/// na ordem pedida, cada uma decidindo sobre o estado **do banco** (não de
/// uma cópia em memória possivelmente desatualizada). Assim dois toques
/// concorrentes em "favoritar" não tentam inserir a mesma chave.
///
/// Uma gravação pedida antes de o armazenamento abrir **espera** a abertura;
/// se a abertura falhou (ou o armazenamento foi fechado), ela falha com
/// [MinhaFeiraUnavailableException] — nunca finge que gravou.
///
/// ## Ciclo de vida
///
/// `novo → abrindo ([load]) → pronto | falhou`, e de qualquer um deles →
/// `fechado` ([close]/[dispose]), sem volta:
///
/// - [load] abre uma única vez (chamadas repetidas devolvem a mesma
///   abertura). Se o store foi fechado **durante** a abertura, nada é
///   publicado: [isLoaded] não vira `true`, ninguém é notificado e a conexão
///   que terminar de abrir é fechada ali mesmo.
/// - [close] marca o store como fechado **na hora**, libera quem esperava a
///   abertura (essas gravações falham com
///   [MinhaFeiraUnavailableException]), espera a gravação em andamento e
///   fecha a conexão. Não espera a abertura em andamento — quem a fecha é o
///   próprio [load], quando ela terminar. É idempotente.
/// - Depois de [dispose], nenhum `notifyListeners`.
///
/// ## Dois fluxos, separados pelo construtor
///
/// - **Legado (v0)** — [MinhaFeiraStore.new]: o fluxo anterior à ativação
///   v1 (o app não o cria mais). Cria o esquema v0 se faltar e não conhece
///   edição. O SQL deste fluxo não mudou.
/// - **v1** — [MinhaFeiraStore.v1]: recebe a edição **explicitamente** e uma
///   conexão já preparada (o coordenador único entrega a conexão só depois
///   de a preparação v1 terminar). Toda leitura e gravação filtra pela
///   edição; o orçamento fica em `orcamentos`; a voz continua global. Não
///   cria nem altera esquema. O app o cria por `MinhaFeiraV1Activation`.
class MinhaFeiraStore extends ChangeNotifier {
  MinhaFeiraStore({Future<Database> Function()? openDatabase})
    : _open = _legacyOpen(openDatabase ?? _defaultOpen),
      editionId = null;

  /// Fluxo v1: [editionId] é obrigatório e validado ([FairEdition.isValidId]);
  /// [openPrepared] entrega a conexão do banco v1 já preparado (ou lança, e
  /// o store fica indisponível com o motivo em [error]). `manualRetry` só é
  /// `true` numa ação explícita do visitante ([retry]).
  MinhaFeiraStore.v1({
    required String editionId,
    required Future<Database> Function({bool manualRetry}) openPrepared,
  }) : _open = ((bool manual) => openPrepared(manualRetry: manual)),
       editionId = _checkedEdition(editionId);

  static Future<Database> Function(bool) _legacyOpen(
    Future<Database> Function() open,
  ) => (_) => open();

  static String _checkedEdition(String id) {
    if (!FairEdition.isValidId(id)) {
      throw ArgumentError.value(id, 'editionId', 'fora do formato de edição');
    }
    return id;
  }

  /// Edição dos dados deste store (fluxo v1), ou `null` no fluxo legado.
  final String? editionId;

  /// Avisado **depois** de uma gravação bem-sucedida de favorito ou de
  /// visita de um expositor (app do comprador: métricas). Recebe o tipo
  /// (`favorito_adicionado`, `favorito_removido`, `visita_marcada`,
  /// `visita_desmarcada`) e o id do expositor. Nunca recebe gastos nem
  /// orçamento. Uma falha aqui não afeta a gravação.
  void Function(String kind, String expositorId)? onMetric;

  void _emit(String kind, String expositorId) {
    try {
      onMetric?.call(kind, expositorId);
    } on Object {
      // métrica nunca atrapalha o Minha Feira
    }
  }

  Future<bool> _visitedNow(Database db, String expositorId) async => (await db.query(
        'visitas',
        columns: ['visitado'],
        where: _where('id_expositor = ? AND visitado = 1'),
        whereArgs: _args([expositorId]),
      )).isNotEmpty;

  bool get _v1 => editionId != null;

  /// `where` do fluxo atual; no v1, prefixado pela edição.
  String _where(String condition) =>
      _v1 ? 'edition_id = ? AND $condition' : condition;

  List<Object?> _args(List<Object?> args) => _v1 ? [editionId, ...args] : args;

  Map<String, Object?> _row(Map<String, Object?> values) =>
      _v1 ? {'edition_id': editionId, ...values} : values;

  /// Próxima posição em `visitas`: depois da maior existente (na edição,
  /// no v1).
  Future<int> _nextOrder(Database db) async {
    final max = _v1
        ? await db.rawQuery(
            'SELECT MAX(ordem) AS m FROM visitas WHERE edition_id = ?',
            [editionId],
          )
        : await db.rawQuery('SELECT MAX(ordem) AS m FROM visitas');
    return ((max.first['m'] as int?) ?? -1) + 1;
  }

  static const String fileName = 'expogo_usuario.db';

  static Future<Database> _defaultOpen() async =>
      openDatabase(p.join(await getDatabasesPath(), fileName));

  final Future<Database> Function(bool manualRetry) _open;
  Database? _db;
  bool _loaded = false;
  bool _closed = false;
  bool _disposed = false;
  Object? _error;

  /// A abertura (única) e o fechamento (único), para chamadas repetidas.
  Future<void>? _loading;
  Future<void>? _closing;

  // Criados sob demanda, não no construtor: um Future pertence à zona em
  // que nasce, e quem constrói o store (um widget test, por exemplo) pode
  // estar numa zona diferente de quem abre e grava.

  /// Concluído quando a abertura termina (com sucesso ou falha) **ou**
  /// quando o store é fechado — o que vier primeiro. Quem espera por ele
  /// confere [_db] em seguida: nunca fica pendurado.
  Completer<void>? _readyCompleter;
  Completer<void> get _ready => _readyCompleter ??= Completer<void>();

  void _settleReady() {
    if (!_ready.isCompleted) _ready.complete();
  }

  /// `notifyListeners` só enquanto o store não foi descartado.
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Fim da última gravação enfileirada (a fila de [_write]).
  Future<void>? _queue;

  List<SavedPlace> _favorites = const [];
  List<VisitItem> _visits = const [];
  List<ExpenseItem> _expenses = const [];
  int? _budgetCents;
  bool _voiceGuidance = false;
  VoiceSpeed _voiceSpeed = VoiceSpeed.normal;
  bool _vibrateOnConfirm = true;

  bool get isLoaded => _loaded;

  /// Abertura (no v1, a preparação) em andamento: ainda sem dados e sem
  /// erro. As gravações pedidas agora esperam.
  bool get isPreparing =>
      _loading != null && !_loaded && _error == null && !_closed;

  /// Falha ao abrir o armazenamento local (a tela avisa; nada é simulado).
  Object? get error => _error;

  List<SavedPlace> get favorites => List.unmodifiable(_favorites);
  List<VisitItem> get planned =>
      List.unmodifiable(_visits.where((v) => !v.visited));
  List<VisitItem> get visited =>
      List.unmodifiable(_visits.where((v) => v.visited));
  List<ExpenseItem> get expenses => List.unmodifiable(_expenses);
  int? get budgetCents => _budgetCents;
  int get spentCents => _expenses.fold(0, (s, e) => s + e.valueCents);

  /// Orientação por voz ligada por padrão na navegação.
  bool get voiceGuidance => _voiceGuidance;

  /// Velocidade da voz das instruções (preferência global, como a voz).
  VoiceSpeed get voiceSpeed => _voiceSpeed;

  /// Vibrar ao tocar em "Cheguei aqui". Ligado por padrão.
  bool get vibrateOnConfirm => _vibrateOnConfirm;

  bool isFavorite(SavedPlaceKind kind, String id) =>
      _favorites.any((f) => f.kind == kind && f.id == id);

  bool isInVisits(String expositorId) =>
      _visits.any((v) => v.place.id == expositorId);

  /// Abre o armazenamento (uma única vez). Nunca lança: a falha fica em
  /// [error] e as gravações passam a falhar explicitamente.
  Future<void> load() => _loading ??= _doLoad();

  /// Se a ação explícita "tentar novamente" faz sentido agora: só no fluxo
  /// v1, depois de uma preparação bloqueada que a admite
  /// (`V1Block.manualRetryAllowed`), com o store aberto.
  bool get canRetry {
    final e = _error;
    return _v1 &&
        !_closed &&
        !_loaded &&
        e is UserDatabaseUnavailable &&
        e.block.manualRetryAllowed;
  }

  /// Ação explícita do visitante: nova abertura, com `manualRetry`. Não
  /// ignora nenhuma verificação (marcador, classe do banco, pré-validação,
  /// backup e conferências continuam valendo) e não apaga nada. Fora de
  /// [canRetry], não faz nada.
  Future<void> retry() {
    if (!canRetry) return Future<void>.value();
    _error = null;
    _readyCompleter = null; // as gravações pedidas agora esperam a nova abertura
    _notify();
    return _loading = _doLoad(manualRetry: true);
  }

  Future<void> _doLoad({bool manualRetry = false}) async {
    Database? db;
    Object? failure;
    try {
      if (!_closed) {
        db = await _open(manualRetry);
        if (!_closed) {
          // O v1 chega pronto (e validado) pelo coordenador: nada de DDL.
          if (!_v1) await _createSchema(db);
          if (!_closed) await _reload(db);
        }
      }
    } catch (e) {
      failure = e;
    }

    if (_closed) {
      // Fechado durante a abertura: nada é publicado, e a conexão que
      // chegou tarde não fica viva.
      await _closeQuietly(db);
      _settleReady();
      return;
    }
    if (failure != null) {
      await _closeQuietly(db);
      _error = failure;
    } else {
      _db = db;
      _loaded = true;
      _error = null;
    }
    _settleReady();
    _notify();
  }

  /// Fecha uma conexão que não chegou a ser publicada. Uma falha aqui não
  /// tem a quem ser entregue (a abertura já falhou ou foi cancelada).
  static Future<void> _closeQuietly(Database? db) async {
    if (db == null) return;
    try {
      await db.close();
    } catch (_) {}
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS favoritos (
        tipo TEXT NOT NULL,
        id TEXT NOT NULL,
        nome TEXT NOT NULL,
        categoria TEXT,
        criado_em INTEGER NOT NULL,
        PRIMARY KEY (tipo, id)
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS visitas (
        id_expositor TEXT PRIMARY KEY,
        nome TEXT NOT NULL,
        categoria TEXT,
        ordem INTEGER NOT NULL,
        visitado INTEGER NOT NULL DEFAULT 0
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS gastos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        descricao TEXT NOT NULL,
        id_expositor TEXT,
        nome_expositor TEXT,
        valor_centavos INTEGER NOT NULL CHECK (valor_centavos > 0),
        criado_em INTEGER NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS preferencias (
        chave TEXT PRIMARY KEY,
        valor TEXT NOT NULL
      )''');
  }

  /// Relê tudo do banco e só então troca o estado em memória: se uma das
  /// leituras falhar, o estado anterior fica inteiro (nunca pela metade).
  Future<void> _reload([Database? from]) async {
    final db = from ?? _db!;
    final byEdition = _v1 ? 'edition_id = ?' : null;
    final editionArgs = _v1 ? [editionId] : null;
    final favorites = [
      for (final r in await db.query(
        'favoritos',
        where: byEdition,
        whereArgs: editionArgs,
        orderBy: 'criado_em',
      ))
        SavedPlace(
          kind: r['tipo'] == 'poi'
              ? SavedPlaceKind.poi
              : SavedPlaceKind.expositor,
          id: r['id'] as String,
          name: r['nome'] as String,
          category: r['categoria'] as String?,
        ),
    ];
    final visits = [
      for (final r in await db.query(
        'visitas',
        where: byEdition,
        whereArgs: editionArgs,
        orderBy: 'ordem',
      ))
        VisitItem(
          place: SavedPlace(
            kind: SavedPlaceKind.expositor,
            id: r['id_expositor'] as String,
            name: r['nome'] as String,
            category: r['categoria'] as String?,
          ),
          visited: (r['visitado'] as int) == 1,
          order: r['ordem'] as int,
        ),
    ];
    final expenses = [
      for (final r in await db.query(
        'gastos',
        where: byEdition,
        whereArgs: editionArgs,
        orderBy: 'criado_em DESC, id DESC',
      ))
        ExpenseItem(
          id: r['id'] as int,
          description: r['descricao'] as String,
          expositor: r['id_expositor'] == null
              ? null
              : SavedPlace(
                  kind: SavedPlaceKind.expositor,
                  id: r['id_expositor'] as String,
                  name: (r['nome_expositor'] ?? r['descricao']) as String,
                ),
          valueCents: r['valor_centavos'] as int,
          createdAt: DateTime.fromMillisecondsSinceEpoch(r['criado_em'] as int),
        ),
    ];
    final prefs = {
      for (final r in await db.query('preferencias'))
        r['chave'] as String: r['valor'] as String,
    };
    // v1: orçamento por edição em `orcamentos` (a chave antiga de
    // `preferencias` fica guardada e é ignorada). Legado: a preferência.
    final int? budget;
    if (_v1) {
      final rows = await db.query(
        'orcamentos',
        columns: ['valor_centavos'],
        where: 'edition_id = ?',
        whereArgs: [editionId],
      );
      budget = rows.isEmpty ? null : rows.single['valor_centavos'] as int;
    } else {
      budget = int.tryParse(prefs['orcamento_centavos'] ?? '');
    }
    _favorites = favorites;
    _visits = visits;
    _expenses = expenses;
    _budgetCents = budget;
    _voiceGuidance = prefs['orientacao_por_voz'] == '1';
    _voiceSpeed = VoiceSpeed.values.firstWhere(
      (v) => v.name == prefs['velocidade_voz'],
      orElse: () => VoiceSpeed.normal,
    );
    _vibrateOnConfirm = prefs['vibrar_ao_confirmar'] != '0';
  }

  /// Fecha o arquivo (fim do app / testes). Idempotente. Gravações pedidas
  /// depois disso — ou que ainda esperavam a abertura — falham; a que já
  /// está gravando termina antes de a conexão ser fechada.
  Future<void> close() => _closing ??= _doClose();

  Future<void> _doClose() async {
    _closed = true;
    _loaded = false;
    _settleReady();
    await _queue;
    final db = _db;
    _db = null;
    await db?.close();
  }

  @override
  void dispose() {
    _disposed = true;
    // Sem `await` (dispose é síncrono), mas sem engolir: uma falha ao
    // fechar é relatada como qualquer erro do framework.
    close().catchError((Object e, StackTrace s) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: e,
          stack: s,
          library: 'expogo',
          context: ErrorDescription('ao fechar o armazenamento de Minha feira'),
        ),
      );
    });
    super.dispose();
  }

  /// Enfileira uma gravação. Ela roda depois de todas as anteriores
  /// (concluídas com sucesso ou não), espera a abertura do armazenamento e
  /// recarrega o estado ao terminar. O erro de uma gravação volta para quem
  /// a pediu e não trava a fila.
  Future<void> _write(Future<void> Function(Database db) action) {
    if (_closed) {
      return Future.error(const MinhaFeiraUnavailableException('fechado'));
    }
    final run = (_queue ?? Future<void>.value()).then((_) async {
      await _ready.future;
      // Aceita antes do fechamento e com o banco aberto: grava (o close
      // espera a fila). Sem banco — a abertura falhou, ou o fechamento
      // chegou antes dela —, falha.
      final db = _db;
      if (db == null) {
        throw MinhaFeiraUnavailableException(_closed ? 'fechado' : _error);
      }
      // Fase 1 — a gravação, uma única vez (nunca repetida).
      Object? failure;
      StackTrace? failureStack;
      try {
        await action(db);
      } on DatabaseException catch (e, s) {
        failure = MinhaFeiraWriteException(e);
        failureStack = s;
      } catch (e, s) {
        // Erro de programação: não é engolido — sai intacto, com a pilha
        // original, depois de o estado ser relido do banco.
        failure = e;
        failureStack = s;
      }

      // Fase 2 — reler o estado do banco. Uma falha aqui não desfaz a fase
      // 1: se ela gravou, o chamador fica sabendo que GRAVOU; se ela já
      // falhou, essa falha continua sendo a principal (não é mascarada).
      try {
        await _reload();
      } on DatabaseException catch (e, s) {
        if (failure == null) {
          failure = MinhaFeiraRefreshException(e);
          failureStack = s;
        }
      }
      _notify();
      if (failure != null) Error.throwWithStackTrace(failure, failureStack!);
    });
    _queue = run.then<void>((_) {}, onError: (_) {});
    return run;
  }

  /// Recusa um valor em centavos que não seja positivo, sem gravar nada.
  static Future<void>? _rejectCents(int cents, String what) => cents > 0
      ? null
      : Future.error(
          ArgumentError.value(cents, what, 'precisa ser maior que zero'),
        );

  Future<void> toggleFavorite(SavedPlace place) => _write((db) async {
    // Decide pelo banco, dentro da fila: nunca por uma cópia antiga.
    final exists = (await db.query(
      'favoritos',
      columns: ['id'],
      where: _where('tipo = ? AND id = ?'),
      whereArgs: _args([place.kind.name, place.id]),
    )).isNotEmpty;
    if (exists) {
      await db.delete(
        'favoritos',
        where: _where('tipo = ? AND id = ?'),
        whereArgs: _args([place.kind.name, place.id]),
      );
    } else {
      await db.insert(
        'favoritos',
        _row({
          'tipo': place.kind.name,
          'id': place.id,
          'nome': place.name,
          'categoria': place.category,
          'criado_em': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    }
    if (place.kind == SavedPlaceKind.expositor) {
      _emit(exists ? 'favorito_removido' : 'favorito_adicionado', place.id);
    }
  });

  /// Adiciona um expositor ao fim dos planejados (se ainda não estiver).
  /// A posição é sempre **depois da maior existente** — remoções deixam
  /// lacunas na coluna `ordem`, e contar os itens repetiria uma posição.
  Future<void> addVisit(SavedPlace expositor) => _write((db) async {
    final exists = (await db.query(
      'visitas',
      columns: ['id_expositor'],
      where: _where('id_expositor = ?'),
      whereArgs: _args([expositor.id]),
    )).isNotEmpty;
    if (exists) return;
    final next = await _nextOrder(db);
    await db.insert(
      'visitas',
      _row({
        'id_expositor': expositor.id,
        'nome': expositor.name,
        'categoria': expositor.category,
        'ordem': next,
        'visitado': 0,
      }),
    );
  });

  Future<void> removeVisit(String expositorId) => _write((db) async {
    await db.delete(
      'visitas',
      where: _where('id_expositor = ?'),
      whereArgs: _args([expositorId]),
    );
  });

  Future<void> setVisited(String expositorId, bool visited) =>
      _write((db) async {
        final before = await _visitedNow(db, expositorId);
        await _setVisitedRow(db, expositorId, visited);
        if (before != visited && await _visitedNow(db, expositorId) == visited) {
          _emit(visited ? 'visita_marcada' : 'visita_desmarcada', expositorId);
        }
      });

  Future<void> _setVisitedRow(Database db, String expositorId, bool visited) =>
        db.update(
          'visitas',
          {'visitado': visited ? 1 : 0},
          where: _where('id_expositor = ?'),
          whereArgs: _args([expositorId]),
        );

  /// Devolve um visitado aos planejados, no **fim** da lista: a posição
  /// passa a ser depois da maior existente (mesma regra de [addVisit]).
  Future<void> returnToPlanned(String expositorId) => _write((db) async {
    final before = await _visitedNow(db, expositorId);
    final next = await _nextOrder(db);
    await db.update(
      'visitas',
      {'visitado': 0, 'ordem': next},
      where: _where('id_expositor = ?'),
      whereArgs: _args([expositorId]),
    );
    if (before) _emit('visita_desmarcada', expositorId);
  });

  /// Restaura status **e** posição de um item ("Desfazer"), com os valores
  /// lidos antes da mudança ([VisitItem.visited] e [VisitItem.order]).
  Future<void> restoreVisit(
    String expositorId, {
    required bool visited,
    required int order,
  }) => _write((db) async {
    await db.update(
      'visitas',
      {'visitado': visited ? 1 : 0, 'ordem': order},
      where: _where('id_expositor = ?'),
      whereArgs: _args([expositorId]),
    );
  });

  /// Reordena os **planejados** (arrastar na lista): o item em [oldIndex]
  /// passa a ficar em [newIndex] (posição final). Os visitados mantêm a
  /// posição relativa deles, depois dos planejados.
  Future<void> reorderPlanned(int oldIndex, int newIndex) => _write((db) async {
    final planned = _visits.where((v) => !v.visited).toList();
    final item = planned.removeAt(oldIndex);
    planned.insert(newIndex, item);
    final ordered = [...planned, ..._visits.where((v) => v.visited)];
    final batch = db.batch();
    for (var i = 0; i < ordered.length; i++) {
      batch.update(
        'visitas',
        {'ordem': i},
        where: _where('id_expositor = ?'),
        whereArgs: _args([ordered[i].place.id]),
      );
    }
    await batch.commit(noResult: true);
  });

  /// Orçamento em centavos (positivo), ou `null` para remover.
  Future<void> setBudget(int? cents) {
    if (cents != null) {
      final rejected = _rejectCents(cents, 'cents');
      if (rejected != null) return rejected;
    }
    return _write((db) async {
      if (_v1) {
        if (cents == null) {
          await db.delete(
            'orcamentos',
            where: 'edition_id = ?',
            whereArgs: [editionId],
          );
        } else {
          await db.insert('orcamentos', {
            'edition_id': editionId,
            'valor_centavos': cents,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        return;
      }
      if (cents == null) {
        await db.delete(
          'preferencias',
          where: 'chave = ?',
          whereArgs: ['orcamento_centavos'],
        );
      } else {
        await db.insert('preferencias', {
          'chave': 'orcamento_centavos',
          'valor': '$cents',
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  /// Gasto em centavos (positivo). Valor inválido falha **antes** de
  /// qualquer gravação.
  Future<void> addExpense({
    required int valueCents,
    String? description,
    SavedPlace? expositor,
  }) {
    final rejected = _rejectCents(valueCents, 'valueCents');
    if (rejected != null) return rejected;
    return _write((db) async {
      await db.insert(
        'gastos',
        _row({
          'descricao': expositor?.name ?? description!,
          'id_expositor': expositor?.id,
          'nome_expositor': expositor?.name,
          'valor_centavos': valueCents,
          'criado_em': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    });
  }

  Future<void> removeExpense(int id) => _write((db) async {
    // No v1, `id` + edição: um gasto de outra edição nunca é removido.
    await db.delete('gastos', where: _where('id = ?'), whereArgs: _args([id]));
  });

  Future<void> setVoiceGuidance(bool on) => _write((db) async {
    await db.insert('preferencias', {
      'chave': 'orientacao_por_voz',
      'valor': on ? '1' : '0',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  /// Só mais uma chave em `preferencias` (sem mudar o esquema do banco).
  Future<void> setVoiceSpeed(VoiceSpeed speed) => _write((db) async {
    await db.insert('preferencias', {
      'chave': 'velocidade_voz',
      'valor': speed.name,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  Future<void> setVibrateOnConfirm(bool on) => _write((db) async {
    await db.insert('preferencias', {
      'chave': 'vibrar_ao_confirmar',
      'valor': on ? '1' : '0',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });
}

/// Velocidade da fala das instruções, com a taxa do sintetizador
/// (`flutter_tts`: 0.5 é a fala normal no Android).
enum VoiceSpeed {
  lenta('Lenta', 0.38),
  normal('Normal', 0.5),
  rapida('Rápida', 0.62);

  final String label;
  final double rate;
  const VoiceSpeed(this.label, this.rate);
}

/// "R$ 1.234,50" — formato brasileiro, sem depender de pacote de i18n.
String formatBrl(int cents) {
  final negative = cents < 0;
  final abs = cents.abs();
  final reais = (abs ~/ 100).toString();
  final buf = StringBuffer();
  for (var i = 0; i < reais.length; i++) {
    if (i > 0 && (reais.length - i) % 3 == 0) buf.write('.');
    buf.write(reais[i]);
  }
  final centavos = (abs % 100).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}R\$ $buf,$centavos';
}

/// Lê um valor digitado em reais ("80", "80,5", "1.234,56", "80.50") em
/// centavos. `null` se não for um valor válido: precisa ser um número
/// finito (nada de "NaN"/"Infinity"), dentro do limite, e o valor **final em
/// centavos** precisa ser positivo — "0,001" vira 0 centavos e é recusado.
int? parseBrl(String text) {
  var t = text.trim().replaceAll('R\$', '').replaceAll(' ', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  }
  final v = double.tryParse(t);
  if (v == null || !v.isFinite || v <= 0 || v > 10000000) return null;
  final cents = (v * 100).round();
  return cents > 0 ? cents : null;
}
