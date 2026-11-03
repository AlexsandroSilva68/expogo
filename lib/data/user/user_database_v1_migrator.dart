import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sqflite/sqflite.dart';

import '../../core/fair_edition.dart';
import 'sqlite_value_codec.dart';
import 'user_database_inspector.dart';
import 'user_database_reader.dart';
import 'user_database_schema.dart';
import 'user_database_snapshot.dart';
import 'user_database_v1_sql.dart';

/// De onde vem o v1: banco novo ou migração de um v0 completo.
enum V1Origin { nova, migracao }

/// Natureza de uma falha, para a política de tentativas entre
/// inicializações (ver `user_database_v1_protocol.dart`).
enum V1FailureKind {
  /// Determinística: a estrutura ou os dados não admitem a operação.
  /// Repetir, com o mesmo banco e o mesmo migrador, dá o mesmo resultado.
  estrutural,

  /// Pode não se repetir (E/S, banco ocupado, exceção inesperada). A
  /// transação foi desfeita: o banco está como antes.
  transitoria,

  /// Não se sabe se a conexão foi liberada (o fechamento falhou). O
  /// resultado não pode ser usado nesta sessão.
  incerta,
}

/// Classe do orçamento v0 (`preferencias.orcamento_centavos`), pela regra do
/// app v0: `int.tryParse` do Dart.
enum LegacyBudgetClass {
  /// Sem a chave.
  ausente,

  /// Interpretável e positivo: vira a linha da edição em `orcamentos`.
  aceito,

  /// Interpretável, mas zero ou negativo: sem linha (o `CHECK` exige > 0).
  naoPositivo,

  /// Não interpretável (vazio, decimal, fora de 64 bits…): sem linha.
  naoInterpretavel,
}

/// Orçamento v0 interpretado. O texto original fica intocado em
/// `preferencias` em todos os casos.
class LegacyBudget {
  final LegacyBudgetClass classe;

  /// Centavos, só em [LegacyBudgetClass.aceito].
  final int? centavos;

  const LegacyBudget(this.classe, [this.centavos]);

  @override
  bool operator ==(Object other) =>
      other is LegacyBudget &&
      other.classe == classe &&
      other.centavos == centavos;

  @override
  int get hashCode => Object.hash(classe, centavos);

  @override
  String toString() => 'LegacyBudget(${classe.name}, $centavos)';
}

/// Interpreta o texto do orçamento v0 **exatamente** como o app v0 o lia
/// (`int.tryParse`): zeros à esquerda, sinal, espaços e hexadecimal (`0x10`
/// → 16) são aceitos; vazio, decimal e valores além de 64 bits, não. É o
/// valor que o visitante via; outra regra mudaria um valor financeiro sem
/// aviso.
LegacyBudget interpretLegacyBudget(String? valor) {
  if (valor == null) return const LegacyBudget(LegacyBudgetClass.ausente);
  final parsed = int.tryParse(valor);
  if (parsed == null) {
    return const LegacyBudget(LegacyBudgetClass.naoInterpretavel);
  }
  if (parsed <= 0) return const LegacyBudget(LegacyBudgetClass.naoPositivo);
  return LegacyBudget(LegacyBudgetClass.aceito, parsed);
}

/// Resultado da pré-validação do v0 (somente leitura).
class V0Prevalidation {
  /// Violações, uma por regra; vazio quando o v0 pode ser migrado.
  final List<String> violacoes;

  /// Orçamento interpretado (só confiável sem violações).
  final LegacyBudget budget;

  const V0Prevalidation(this.violacoes, this.budget);

  bool get ok => violacoes.isEmpty;
}

/// Pré-validação rigorosa do v0: **qualquer** violação recusa a migração
/// inteira, sem descartar, normalizar ou inventar valores. Só leituras.
///
/// Não confere o esquema: o chamador já exigiu `v0Completo` do
/// classificador.
Future<V0Prevalidation> prevalidateV0(DatabaseExecutor db) async {
  final violacoes = <String>[];
  for (final check in v0DataChecks.entries) {
    final n = Sqflite.firstIntValue(await db.rawQuery(check.value));
    if (n != 0) violacoes.add('${check.key}: $n linha(s) fora do contrato');
  }
  final rows = await db.rawQuery(v0SelectBudget, [v0BudgetKey]);
  var budget = const LegacyBudget(LegacyBudgetClass.ausente);
  if (rows.isNotEmpty) {
    // `preferencias.chave` é PK: no máximo uma linha.
    final row = rows.single;
    if (row['t'] != 'text') {
      violacoes.add('preferencias: $v0BudgetKey do tipo ${row['t']}');
    } else {
      budget = interpretLegacyBudget(row['valor'] as String);
    }
  }
  return V0Prevalidation(List.unmodifiable(violacoes), budget);
}

/// Pontos da migração e da criação, na ordem; [UserDatabaseV1Migrator] chama
/// o gancho de teste depois de cada um.
enum V1Step {
  // Criação nova.
  criarFavoritos,
  criarVisitas,
  criarGastos,
  alterarGastos,
  criarGatilhoInsert,
  criarGatilhoUpdate,
  criarPreferencias,
  criarOrcamentos,
  // Migração.
  renomearFavoritos,
  copiarFavoritos,
  renomearVisitas,
  copiarVisitas,
  atualizarGastos,
  inserirOrcamento,
  conferencias,
  dropFavoritosV0,
  dropVisitasV0,
  // Ambos: depois da validação final, imediatamente antes do commit.
  validacaoFinal,
}

/// Resultado de uma criação ou migração.
sealed class V1MigrationOutcome {
  const V1MigrationOutcome();
}

/// O commit aconteceu e uma classificação somente leitura, numa conexão
/// separada, confirmou `v1Completo`.
class V1Migrated extends V1MigrationOutcome {
  final V1Origin origin;

  /// Orçamento v0 interpretado (só na migração).
  final LegacyBudget? budget;

  const V1Migrated(this.origin, [this.budget]);

  @override
  String toString() => 'V1Migrated(${origin.name}, $budget)';
}

class V1MigrationFailed extends V1MigrationOutcome {
  final V1FailureKind kind;

  /// Código estável do ponto de falha (para diagnóstico e testes).
  final String codigo;

  /// Detalhe legível. Nunca contém valores de linhas do visitante.
  final String detalhe;

  const V1MigrationFailed(this.kind, this.codigo, this.detalhe);

  @override
  String toString() =>
      'V1MigrationFailed(${kind.name}, $codigo: $detalhe)';
}

/// Gancho de teste chamado depois de cada [V1Step], dentro da transação.
typedef V1StepHook = Future<void> Function(V1Step step);

/// Erro que interrompe o callback de versão (e desfaz a transação).
class _Abort implements Exception {
  final V1FailureKind kind;
  final String codigo;
  final String detalhe;
  const _Abort(this.kind, this.codigo, this.detalhe);

  @override
  String toString() => '_Abort($codigo: $detalhe)';
}

/// Criação e migração v0 → v1 do banco do visitante (contrato v1).
///
/// **Isolado:** não é chamado pelo app. Recebe a fábrica e o caminho de
/// quem o usa; a coordenação (classificação prévia, backup, marcador e
/// política de tentativas) é do protocolo de preparação.
///
/// ## Transação
///
/// Toda a escrita acontece no callback de versão do sqflite, que roda
/// dentro de `BEGIN EXCLUSIVE` e grava `user_version = 1` antes do commit
/// (sondas N16/H8: P01, P02, P10, P11). Não há `BEGIN`/`COMMIT` manual:
/// qualquer exceção desfaz tudo e a abertura falha.
///
/// ## Verificações dentro da transação
///
/// 1. Classificação na própria conexão: `vazia` (criação) ou `v0Completo`
///    (migração); qualquer outra classe aborta.
/// 2. Migração: o hash canônico do S0 recalculado na conexão precisa ser o
///    do selo do backup; e a pré-validação é refeita sob a trava.
/// 3. Depois dos passos: conferências por valor **e** tipo de armazenamento
///    (`favoritos`/`visitas` contra as tabelas `*_v0`; colunas antigas de
///    `gastos`, `preferencias` e `sqlite_sequence` contra o estado inicial;
///    `orcamentos` contra a política do orçamento).
/// 4. **Depois dos `DROP`**, antes do retorno do callback: validação final
///    do esquema definitivo com o classificador v1 e as contagens.
///
/// ## Versão
///
/// `onDowngrade` e `onUpgrade` lançam: um banco com `user_version` maior
/// que 1 (ou negativo) nunca é rebaixado nem alterado. Um banco já em v1
/// não dispara callback e é recusado como `semCallback`.
class UserDatabaseV1Migrator {
  UserDatabaseV1Migrator({
    required this.factory,
    required this.path,
    this.editionId = FairEdition.currentId,
    this.inspector = const UserDatabaseInspector(),
    @visibleForTesting this.afterStep,
  });

  final DatabaseFactory factory;
  final String path;
  final String editionId;
  final UserDatabaseInspector inspector;

  /// Só para testes: chamado depois de cada passo, dentro da transação.
  final V1StepHook? afterStep;

  /// Cria o v1 num banco ausente ou vazio.
  Future<V1MigrationOutcome> createNew() => _run(V1Origin.nova, null);

  /// Migra um v0 completo. [expectedS0AppSha256] é o hash canônico do S0
  /// registrado no selo do backup publicado.
  Future<V1MigrationOutcome> migrate({required String expectedS0AppSha256}) =>
      _run(V1Origin.migracao, expectedS0AppSha256);

  Future<V1MigrationOutcome> _run(V1Origin origin, String? expectedS0) async {
    if (!FairEdition.isValidId(editionId)) {
      return const V1MigrationFailed(
        V1FailureKind.estrutural,
        'edicaoInvalida',
        'identificador de edição fora do formato',
      );
    }

    var callbackRan = false;
    LegacyBudget? budget;
    final Database db;
    try {
      db = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          singleInstance: false,
          onCreate: (txn, version) async {
            callbackRan = true;
            budget = origin == V1Origin.nova
                ? await _create(txn)
                : await _migrate(txn, expectedS0!);
          },
          onUpgrade: (txn, from, to) async => throw _Abort(
            V1FailureKind.estrutural,
            'versaoInesperada',
            'user_version $from não admite abertura com versão $to',
          ),
          onDowngrade: (txn, from, to) async => throw _Abort(
            V1FailureKind.estrutural,
            'versaoFutura',
            'user_version $from é de um app mais novo; nunca é rebaixado',
          ),
        ),
      );
    } on _Abort catch (e) {
      return V1MigrationFailed(e.kind, e.codigo, e.detalhe);
    } on DatabaseException catch (e) {
      return V1MigrationFailed(_kindOf(e), 'sqlite', '$e');
    } catch (e) {
      return V1MigrationFailed(V1FailureKind.transitoria, 'excecao', '$e');
    }

    V1MigrationFailed? failure;
    try {
      final version = await db.getVersion();
      if (!callbackRan) {
        failure = V1MigrationFailed(
          V1FailureKind.estrutural,
          'semCallback',
          'o banco já estava com user_version $version; nada foi feito',
        );
      } else if (version != 1) {
        failure = V1MigrationFailed(
          V1FailureKind.estrutural,
          'versaoFinal',
          'user_version $version depois do commit',
        );
      }
    } catch (e) {
      failure = V1MigrationFailed(V1FailureKind.transitoria, 'versaoFinal', '$e');
    }
    try {
      await db.close();
    } catch (e) {
      return V1MigrationFailed(
        V1FailureKind.incerta,
        'fechamento',
        'fechamento falhou ($e)${failure == null ? '' : '; antes: $failure'}',
      );
    }
    if (failure != null) return failure;

    // Depois do commit: classificação somente leitura numa conexão nova.
    final Database ro;
    try {
      ro = await factory.openDatabase(
        path,
        options: UserDatabaseReader.openOptions,
      );
    } catch (e) {
      return V1MigrationFailed(
        V1FailureKind.transitoria,
        'posCommit',
        'abertura somente leitura falhou: $e',
      );
    }
    UserDatabaseInspection? inspection;
    Object? readError;
    try {
      inspection = await inspector.inspect(ro);
    } catch (e) {
      readError = e;
    }
    try {
      await ro.close();
    } catch (e) {
      return V1MigrationFailed(
        V1FailureKind.incerta,
        'fechamento',
        'fechamento da conexão de conferência falhou: $e',
      );
    }
    if (readError != null) {
      return V1MigrationFailed(
        V1FailureKind.transitoria,
        'posCommit',
        'classificação falhou: $readError',
      );
    }
    if (inspection!.classe != UserDatabaseClass.v1Completo) {
      return V1MigrationFailed(
        V1FailureKind.estrutural,
        'posCommit',
        'classe ${inspection.classe.name} depois do commit: '
            '${inspection.motivos}',
      );
    }
    return V1Migrated(origin, budget);
  }

  // ------------------------------------------------------------- criação

  Future<LegacyBudget?> _create(Database txn) async {
    await _requireClass(txn, UserDatabaseClass.vazia);
    const steps = [
      (V1Step.criarFavoritos, v1FavoritosDdl),
      (V1Step.criarVisitas, v1VisitasDdl),
      (V1Step.criarGastos, v0GastosDdl),
      (V1Step.alterarGastos, v1AlterGastos),
      (V1Step.criarGatilhoInsert, v1GatilhoInsertDdl),
      (V1Step.criarGatilhoUpdate, v1GatilhoUpdateDdl),
      (V1Step.criarPreferencias, v0PreferenciasDdl),
      (V1Step.criarOrcamentos, v1OrcamentosDdl),
    ];
    for (final (step, sql) in steps) {
      await txn.execute(sql);
      await _after(step);
    }
    await _finalValidation(txn, const {
      'favoritos': 0,
      'visitas': 0,
      'gastos': 0,
      'preferencias': 0,
      'orcamentos': 0,
    });
    await _after(V1Step.validacaoFinal);
    return null;
  }

  // ------------------------------------------------------------ migração

  Future<LegacyBudget> _migrate(Database txn, String expectedS0) async {
    await _requireClass(txn, UserDatabaseClass.v0Completo);

    // O S0 desta conexão, sob a trava, precisa ser o do backup.
    final snapshot = await UserDatabaseSnapshot.capture(txn);
    final s0 = sha256.convert(encodeS0AppCanonical(snapshot.app)).toString();
    if (s0 != expectedS0) {
      throw const _Abort(
        V1FailureKind.estrutural,
        's0Divergente',
        'o banco mudou depois do backup (hash do S0 diferente do selo)',
      );
    }

    final pre = await prevalidateV0(txn);
    if (!pre.ok) {
      throw _Abort(
        V1FailureKind.estrutural,
        'preValidacao',
        pre.violacoes.join('; '),
      );
    }

    final counts = <String, int>{
      for (final t in ['favoritos', 'visitas', 'gastos', 'preferencias'])
        t: await _count(txn, t),
    };
    final gastosAntes = await txn.rawQuery(gastosV0Columns);
    final prefsAntes = await txn.rawQuery(preferenciasRows);
    final seqAntes = await txn.rawQuery(sequenciaRows);
    final ed = [editionId];

    await _exec(txn, V1Step.renomearFavoritos, v1RenameFavoritos);
    await _exec(txn, V1Step.criarFavoritos, v1FavoritosDdl);
    await _exec(txn, V1Step.copiarFavoritos, v1CopyFavoritos, ed);
    await _exec(txn, V1Step.renomearVisitas, v1RenameVisitas);
    await _exec(txn, V1Step.criarVisitas, v1VisitasDdl);
    await _exec(txn, V1Step.copiarVisitas, v1CopyVisitas, ed);
    await _exec(txn, V1Step.alterarGastos, v1AlterGastos);

    final updated = await txn.rawUpdate(v1UpdateGastosEdition, ed);
    if (updated != counts['gastos']) {
      throw _Abort(
        V1FailureKind.estrutural,
        'conferencia',
        'UPDATE de gastos alterou $updated de ${counts['gastos']} linhas',
      );
    }
    await _after(V1Step.atualizarGastos);

    // Gatilhos só depois do UPDATE: a sentinela '' ainda estava nas linhas.
    await _exec(txn, V1Step.criarGatilhoInsert, v1GatilhoInsertDdl);
    await _exec(txn, V1Step.criarGatilhoUpdate, v1GatilhoUpdateDdl);
    await _exec(txn, V1Step.criarOrcamentos, v1OrcamentosDdl);
    if (pre.budget.classe == LegacyBudgetClass.aceito) {
      await _exec(txn, V1Step.inserirOrcamento, v1InsertOrcamento, [
        editionId,
        pre.budget.centavos,
      ]);
    }

    // Conferências, ainda com as tabelas *_v0.
    final problems = <String>[];
    if (await _int(txn, v1DiffFavoritos, [editionId, editionId]) != 0) {
      problems.add('favoritos diferentes de favoritos_v0');
    }
    if (await _int(txn, v1DiffVisitas, [editionId, editionId]) != 0) {
      problems.add('visitas diferentes de visitas_v0');
    }
    for (final t in ['favoritos', 'visitas']) {
      if (await _count(txn, t) != counts[t] ||
          await _count(txn, '${t}_v0') != counts[t]) {
        problems.add('contagem de $t');
      }
    }
    if (!_sameRows(gastosAntes, await txn.rawQuery(gastosV0Columns))) {
      problems.add('colunas antigas de gastos alteradas');
    }
    if (await _int(txn, gastosForaDaEdicao, ed) != 0) {
      problems.add('gastos fora da edição');
    }
    if (!_sameRows(prefsAntes, await txn.rawQuery(preferenciasRows))) {
      problems.add('preferencias alteradas');
    }
    if (!_sameRows(seqAntes, await txn.rawQuery(sequenciaRows))) {
      problems.add('sqlite_sequence alterada');
    }
    final orcamentos = await txn.rawQuery(orcamentosRows);
    final expectedBudget = pre.budget.classe == LegacyBudgetClass.aceito
        ? [
            {
              'edition_id': editionId,
              'valor_centavos': pre.budget.centavos,
              't_valor': 'integer',
            },
          ]
        : const <Map<String, Object?>>[];
    if (!_sameRows(expectedBudget, orcamentos)) {
      problems.add('orcamentos diferente da política do orçamento');
    }
    if (problems.isNotEmpty) {
      throw _Abort(
        V1FailureKind.estrutural,
        'conferencia',
        problems.join('; '),
      );
    }
    await _after(V1Step.conferencias);

    await _exec(txn, V1Step.dropFavoritosV0, v1DropFavoritosV0);
    await _exec(txn, V1Step.dropVisitasV0, v1DropVisitasV0);

    await _finalValidation(txn, {
      ...counts,
      'orcamentos': expectedBudget.length,
    });
    await _after(V1Step.validacaoFinal);
    return pre.budget;
  }

  // ---------------------------------------------------------- auxiliares

  Future<void> _requireClass(Database txn, UserDatabaseClass expected) async {
    final inspection = await inspector.inspect(txn);
    if (inspection.classe != expected) {
      throw _Abort(
        V1FailureKind.estrutural,
        'classeInesperada',
        'esperado ${expected.name}, encontrado ${inspection.classe.name} '
            '${inspection.motivos}',
      );
    }
  }

  /// Validação do esquema **definitivo** (depois dos `DROP`), dentro da
  /// transação: o classificador v1 completo e as contagens esperadas.
  Future<void> _finalValidation(
    Database txn,
    Map<String, int> expectedCounts,
  ) async {
    final inspection = await inspector.inspectAsV1(txn);
    if (inspection.classe != UserDatabaseClass.v1Completo) {
      throw _Abort(
        V1FailureKind.estrutural,
        'validacaoFinal',
        '${inspection.classe.name}: ${inspection.motivos}',
      );
    }
    for (final e in expectedCounts.entries) {
      final n = await _count(txn, e.key);
      if (n != e.value) {
        throw _Abort(
          V1FailureKind.estrutural,
          'validacaoFinal',
          '${e.key} com $n linhas; esperado ${e.value}',
        );
      }
    }
    if (await _int(txn, restosV0) != 0) {
      throw const _Abort(
        V1FailureKind.estrutural,
        'validacaoFinal',
        'tabelas *_v0 ainda presentes',
      );
    }
  }

  Future<void> _exec(
    Database txn,
    V1Step step,
    String sql, [
    List<Object?>? args,
  ]) async {
    await txn.execute(sql, args);
    await _after(step);
  }

  Future<void> _after(V1Step step) async {
    final hook = afterStep;
    if (hook != null) await hook(step);
  }

  static Future<int> _count(Database txn, String table) =>
      _int(txn, countQueries[table]!);

  static Future<int> _int(
    Database txn,
    String sql, [
    List<Object?>? args,
  ]) async =>
      Sqflite.firstIntValue(await txn.rawQuery(sql, args)) ?? -1;

  /// Igualdade exata de linhas (mesmas chaves, valores e ordem). As
  /// consultas comparadas trazem o `typeof` de cada coluna ao lado do valor.
  static bool _sameRows(
    List<Map<String, Object?>> a,
    List<Map<String, Object?>> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (jsonEncode(a[i]) != jsonEncode(b[i])) return false;
    }
    return true;
  }

  /// Ocupado, travado, E/S, disco cheio, abertura ou memória: transitória.
  /// Qualquer outra recusa do SQLite (constraint, sintaxe) é estrutural.
  static V1FailureKind _kindOf(DatabaseException e) {
    final code = e.getResultCode();
    const transient = {5, 6, 7, 10, 13, 14};
    if (code != null && transient.contains(code & 0xff)) {
      return V1FailureKind.transitoria;
    }
    if (e.isOpenFailedError() || e.isDatabaseClosedError()) {
      return V1FailureKind.transitoria;
    }
    return V1FailureKind.estrutural;
  }
}
