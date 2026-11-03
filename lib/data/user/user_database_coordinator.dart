import 'package:sqflite/sqflite.dart';

import 'user_database_exclusivity.dart';
import 'user_database_v1_protocol.dart';

/// A preparação v1 terminou em bloqueio (ou o banco está em uso): o Minha
/// Feira fica indisponível nesta sessão, com o motivo.
class UserDatabaseUnavailable implements Exception {
  final V1Block block;
  const UserDatabaseUnavailable(this.block);

  @override
  String toString() => 'UserDatabaseUnavailable(${block.codigo}: ${block.motivo})';
}

/// Uma preparação v1 (normalmente [UserDatabaseV1Preparation.run]).
typedef PrepareUserDatabaseV1 =
    Future<V1PreparationResult> Function({bool manualRetry});

/// Coordenador **único** da abertura do banco do visitante no fluxo v1.
///
/// - **Uma preparação por processo:** [prepare] devolve sempre o mesmo
///   `Future` (chamadas concorrentes esperam a mesma preparação, nunca
///   disparam outra). Só uma ação explícita ([prepare] com `manualRetry`),
///   depois de um bloqueio que a admita, inicia nova preparação.
/// - **Ninguém abre o banco durante a preparação:** a conexão de uso só é
///   aberta depois que a preparação termina em [V1Ready].
/// - **Um consumidor por vez:** a conexão entregue por [open] pertence a um
///   store; outra abertura só é aceita depois de ela ser fechada.
///
/// Não tem caminho padrão: quem o cria informa a fábrica e o caminho. Nada
/// no app o cria nesta etapa (a ativação operacional está desligada).
class UserDatabaseCoordinator {
  UserDatabaseCoordinator({
    required this.factory,
    required this.databasePath,
    required this.preparation,
  });

  /// Coordenador sobre uma [UserDatabaseV1Preparation] (mesma fábrica e
  /// mesmo caminho).
  factory UserDatabaseCoordinator.forPreparation(
    UserDatabaseV1Preparation preparation,
  ) => UserDatabaseCoordinator(
    factory: preparation.factory,
    databasePath: preparation.databasePath,
    preparation: preparation.run,
  );

  final DatabaseFactory factory;
  final String databasePath;

  /// A preparação injetada (uma execução por chamada).
  final PrepareUserDatabaseV1 preparation;

  /// A preparação atual (em andamento ou a última concluída).
  Future<V1PreparationResult>? _preparation;

  /// Resultado da última preparação **concluída**; `null` enquanto uma
  /// nova está em andamento (o resultado anterior deixa de valer).
  V1PreparationResult? _last;

  /// Uma preparação está em andamento (controle próprio, separado da
  /// abertura): nunca duas ao mesmo tempo.
  bool _preparing = false;

  /// Uma abertura de uso está em andamento (um consumidor por vez).
  bool _opening = false;
  Database? _leased;

  /// Resultado da última preparação concluída (diagnóstico e interface).
  V1PreparationResult? get lastResult => _last;

  /// Quantas preparações já começaram neste processo (diagnóstico).
  int get preparationsStarted => _started;
  int _started = 0;

  /// A preparação deste processo (compartilhada).
  ///
  /// - Em andamento: todas as chamadas recebem o mesmo `Future`, inclusive
  ///   com [manualRetry] — nunca há duas preparações simultâneas.
  /// - Concluída em [V1Ready] ou num bloqueio sem ação manual: devolve o
  ///   mesmo resultado.
  /// - Concluída num bloqueio que admite ação manual: só uma chamada com
  ///   [manualRetry] inicia outra, e nunca com a conexão de uso entregue e
  ///   aberta. A ação explícita não ignora nenhuma verificação: só passa a
  ///   `manualRetry` adiante para a política de tentativas.
  Future<V1PreparationResult> prepare({bool manualRetry = false}) {
    final current = _preparation;
    if (current != null) {
      if (_preparing) return current;
      final last = _last;
      final leased = _leased;
      final retry = manualRetry &&
          last is V1Blocked &&
          last.block.manualRetryAllowed &&
          !(leased != null && leased.isOpen);
      if (!retry) return current;
    }
    _preparing = true;
    _last = null; // o resultado anterior não vale durante a nova tentativa
    _started++;
    return _preparation = _run(manualRetry);
  }

  Future<V1PreparationResult> _run(bool manualRetry) async {
    V1PreparationResult result;
    try {
      result = await preparation(manualRetry: manualRetry);
    } catch (e) {
      result = V1Blocked(
        V1Block('preparacaoFalhou', '$e', manualRetryAllowed: true),
      );
    } finally {
      _preparing = false;
    }
    _last = result;
    return result;
  }

  /// Entrega a conexão de uso do banco v1, depois da preparação. Lança
  /// [UserDatabaseUnavailable] se a preparação bloqueou, se a conexão já
  /// está com outro consumidor ou se o banco não está na versão 1.
  Future<Database> open({bool manualRetry = false}) async {
    final leased = _leased;
    if (_opening || (leased != null && leased.isOpen)) {
      throw const UserDatabaseUnavailable(
        V1Block('emUso', 'o banco do visitante já está aberto por outro consumidor'),
      );
    }
    _leased = null;
    _opening = true;
    try {
      final result = await prepare(manualRetry: manualRetry);
      if (result is V1Blocked) throw UserDatabaseUnavailable(result.block);

      final db = await factory.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final int version;
      try {
        version = await db.getVersion();
      } catch (_) {
        await db.close();
        rethrow;
      }
      if (version != 1) {
        await db.close();
        throw UserDatabaseUnavailable(
          V1Block('versaoInesperada', 'user_version $version depois da preparação'),
        );
      }
      _leased = db;
      UserDatabaseExclusivity.registerConnection(databasePath, db);
      return db;
    } finally {
      _opening = false;
    }
  }
}
