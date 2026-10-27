import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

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
class MinhaFeiraStore extends ChangeNotifier {
  MinhaFeiraStore({Future<Database> Function()? openDatabase})
    : _open = openDatabase ?? _defaultOpen;

  static const String fileName = 'expogo_usuario.db';

  static Future<Database> _defaultOpen() async =>
      openDatabase(p.join(await getDatabasesPath(), fileName));

  final Future<Database> Function() _open;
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

  bool get isLoaded => _loaded;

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

  bool isFavorite(SavedPlaceKind kind, String id) =>
      _favorites.any((f) => f.kind == kind && f.id == id);

  bool isInVisits(String expositorId) =>
      _visits.any((v) => v.place.id == expositorId);

  /// Abre o armazenamento (uma única vez). Nunca lança: a falha fica em
  /// [error] e as gravações passam a falhar explicitamente.
  Future<void> load() => _loading ??= _doLoad();

  Future<void> _doLoad() async {
    Database? db;
    Object? failure;
    try {
      if (!_closed) {
        db = await _open();
        if (!_closed) {
          await _createSchema(db);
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
    final favorites = [
      for (final r in await db.query('favoritos', orderBy: 'criado_em'))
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
      for (final r in await db.query('visitas', orderBy: 'ordem'))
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
    _favorites = favorites;
    _visits = visits;
    _expenses = expenses;
    _budgetCents = int.tryParse(prefs['orcamento_centavos'] ?? '');
    _voiceGuidance = prefs['orientacao_por_voz'] == '1';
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
      where: 'tipo = ? AND id = ?',
      whereArgs: [place.kind.name, place.id],
    )).isNotEmpty;
    if (exists) {
      await db.delete(
        'favoritos',
        where: 'tipo = ? AND id = ?',
        whereArgs: [place.kind.name, place.id],
      );
    } else {
      await db.insert('favoritos', {
        'tipo': place.kind.name,
        'id': place.id,
        'nome': place.name,
        'categoria': place.category,
        'criado_em': DateTime.now().millisecondsSinceEpoch,
      });
    }
  });

  /// Adiciona um expositor ao fim dos planejados (se ainda não estiver).
  /// A posição é sempre **depois da maior existente** — remoções deixam
  /// lacunas na coluna `ordem`, e contar os itens repetiria uma posição.
  Future<void> addVisit(SavedPlace expositor) => _write((db) async {
    final exists = (await db.query(
      'visitas',
      columns: ['id_expositor'],
      where: 'id_expositor = ?',
      whereArgs: [expositor.id],
    )).isNotEmpty;
    if (exists) return;
    final max = await db.rawQuery('SELECT MAX(ordem) AS m FROM visitas');
    final next = ((max.first['m'] as int?) ?? -1) + 1;
    await db.insert('visitas', {
      'id_expositor': expositor.id,
      'nome': expositor.name,
      'categoria': expositor.category,
      'ordem': next,
      'visitado': 0,
    });
  });

  Future<void> removeVisit(String expositorId) => _write((db) async {
    await db.delete(
      'visitas',
      where: 'id_expositor = ?',
      whereArgs: [expositorId],
    );
  });

  Future<void> setVisited(String expositorId, bool visited) =>
      _write((db) async {
        await db.update(
          'visitas',
          {'visitado': visited ? 1 : 0},
          where: 'id_expositor = ?',
          whereArgs: [expositorId],
        );
      });

  /// Devolve um visitado aos planejados, no **fim** da lista: a posição
  /// passa a ser depois da maior existente (mesma regra de [addVisit]).
  Future<void> returnToPlanned(String expositorId) => _write((db) async {
    final max = await db.rawQuery('SELECT MAX(ordem) AS m FROM visitas');
    final next = ((max.first['m'] as int?) ?? -1) + 1;
    await db.update(
      'visitas',
      {'visitado': 0, 'ordem': next},
      where: 'id_expositor = ?',
      whereArgs: [expositorId],
    );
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
      where: 'id_expositor = ?',
      whereArgs: [expositorId],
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
        where: 'id_expositor = ?',
        whereArgs: [ordered[i].place.id],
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
      await db.insert('gastos', {
        'descricao': expositor?.name ?? description!,
        'id_expositor': expositor?.id,
        'nome_expositor': expositor?.name,
        'valor_centavos': valueCents,
        'criado_em': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  Future<void> removeExpense(int id) => _write((db) async {
    await db.delete('gastos', where: 'id = ?', whereArgs: [id]);
  });

  Future<void> setVoiceGuidance(bool on) => _write((db) async {
    await db.insert('preferencias', {
      'chave': 'orientacao_por_voz',
      'valor': on ? '1' : '0',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });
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
