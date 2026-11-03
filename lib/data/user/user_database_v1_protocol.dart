import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../core/fair_edition.dart';
import 'user_database_backup.dart';
import 'user_database_gate.dart';
import 'user_database_inspector.dart';
import 'user_database_marker.dart';
import 'user_database_reader.dart';
import 'user_database_recovery.dart';
import 'user_database_schema.dart';
import 'user_database_staging_cleanup.dart';
import 'user_database_v1_migrator.dart';

// ==========================================================================
// Política de tentativas (aprovada em 2026-11-03)
// ==========================================================================

/// Política de tentativas entre inicializações (F5.3.2C, aprovada em
/// 2026-11-03).
///
/// No máximo **uma** tentativa por inicialização (a preparação roda uma vez
/// por boot). Entre inicializações, a decisão depende da **natureza** do
/// último resultado registrado no marcador, nunca só de um contador:
///
/// - **transitória / incerta:** nova tentativa no próximo boot, sempre.
///   Nada foi alterado (rollback) ou a sessão anterior terminou.
/// - **interrupção** (marcador `emAndamento` com o banco intacto): nova
///   tentativa; a partir de [maxInterrupcoesSeguidas] interrupções
///   seguidas, as tentativas **automáticas** param (proteção contra um
///   ciclo em que a própria migração derruba o app a cada boot) e só uma
///   ação explícita do visitante ("tentar novamente") inicia outra.
/// - **estrutural:** determinística — repetir dá o mesmo resultado. Sem
///   tentativa automática enquanto o migrador for o mesmo; uma versão nova
///   do migrador ou a ação explícita do visitante reabrem a tentativa.
///
/// Nenhum caso é bloqueio permanente: o bloqueio vale para a sessão e é
/// reavaliado a cada boot, e a ação explícita sempre permite tentar.
///
/// ## Contador de interrupções (persistente, no marcador)
///
/// - **Incrementa** quando uma tentativa começa e o marcador anterior dizia
///   `emAndamento` (a tentativa anterior não chegou a registrar resultado).
/// - **Volta a 0** quando uma tentativa registra qualquer resultado
///   (transitória, estrutural, incerta) ou conclui (`pronto`).
/// - **A ação explícita não o zera:** ela autoriza uma tentativa; se essa
///   também for interrompida, o boot seguinte volta a bloquear.
/// - Pode ficar **abaixo** do real depois de uma queda de energia (limite de
///   durabilidade do marcador); nunca acima.
///
/// ## O que a ação explícita não faz
///
/// Ela só desliga esta política. Continuam valendo, antes e depois dela:
/// marcador inválido ou ilegível (bloqueia, intocado), classe do banco
/// (divergente, parcial, futura… bloqueiam), pré-validação, backup com o S0
/// esperado, conferências e rollback do migrador. Nada é apagado nem
/// sobrescrito por causa dela.
class V1AttemptPolicy {
  const V1AttemptPolicy({this.maxInterrupcoesSeguidas = 3});

  final int maxInterrupcoesSeguidas;

  /// `null`: pode tentar. Senão, o bloqueio desta sessão.
  V1Block? evaluate(InstallationMarker m, {required bool manualRetry}) {
    if (manualRetry) return null;
    switch (m.ultimoResultado) {
      case MarkerAttemptResult.transitoria:
      case MarkerAttemptResult.incerta:
        return null;
      case MarkerAttemptResult.emAndamento:
        if (m.interrupcoesSeguidas + 1 >= maxInterrupcoesSeguidas) {
          return const V1Block(
            'interrupcoesRepetidas',
            'a preparação foi interrompida em inicializações seguidas',
            manualRetryAllowed: true,
          );
        }
        return null;
      case MarkerAttemptResult.estrutural:
        if (m.migrador == InstallationMarker.currentMigratorVersion) {
          return const V1Block(
            'falhaEstrutural',
            'a última tentativa falhou de forma determinística',
            manualRetryAllowed: true,
          );
        }
        return null;
      case MarkerAttemptResult.concluida:
        return const V1Block('marcadorIncoerente', 'preparando com concluida');
    }
  }
}

// ==========================================================================
// Decisão de boot (pura)
// ==========================================================================

/// Bloqueio do Minha Feira nesta sessão. Os dados e a evidência ficam
/// intactos.
class V1Block {
  final String codigo;
  final String motivo;

  /// Se a ação explícita "tentar novamente" faz sentido.
  final bool manualRetryAllowed;

  const V1Block(this.codigo, this.motivo, {this.manualRetryAllowed = false});

  @override
  String toString() => 'V1Block($codigo: $motivo)';
}

sealed class V1BootDecision {
  const V1BootDecision();
}

/// v1 válido com marcador `pronto`: abrir.
class V1OpenDecision extends V1BootDecision {
  const V1OpenDecision();
}

/// v1 válido com `preparando`: o commit aconteceu, faltou gravar `pronto`.
class V1FinalizeDecision extends V1BootDecision {
  final MarkerValid marker;
  const V1FinalizeDecision(this.marker);
}

/// v1 válido sem marcador: gravar `pronto(reconstituido)`.
class V1ReconstituteDecision extends V1BootDecision {
  const V1ReconstituteDecision();
}

/// Criar o v1 (banco ausente ou vazio). [previous] é o marcador
/// `preparando(nova)` de uma tentativa anterior, se houver.
class V1CreateDecision extends V1BootDecision {
  final MarkerValid? previous;
  const V1CreateDecision([this.previous]);
}

/// Migrar o v0. Numa nova tentativa, [previous] traz o S0 que o backup
/// precisa ter.
class V1MigrateDecision extends V1BootDecision {
  final MarkerValid? previous;
  const V1MigrateDecision([this.previous]);
}

class V1BlockDecision extends V1BootDecision {
  final V1Block block;
  const V1BlockDecision(this.block);
}

/// Decide o que fazer neste boot (contrato v1, §4, com as decisões de
/// 2026-11-02: marcador inválido **bloqueia**, sem reconstituir).
///
/// [classe] é `null` quando o arquivo do banco não existe. Função pura:
/// nada é lido nem gravado aqui.
V1BootDecision decideV1Boot({
  required UserDatabaseClass? classe,
  required MarkerRead marker,
  required bool backupPresente,
  bool manualRetry = false,
  V1AttemptPolicy policy = const V1AttemptPolicy(),
}) {
  V1BootDecision block(String c, String m, {bool retry = false}) =>
      V1BlockDecision(V1Block(c, m, manualRetryAllowed: retry));

  // Marcador ilegível ou inválido: nunca é sobrescrito, e a combinação não
  // pode ser reconhecida. Os dados ficam como estão.
  switch (marker) {
    case MarkerUnreadable(:final motivo):
      return block('marcadorIlegivel', motivo, retry: true);
    case MarkerInvalid(:final motivo):
      return block('marcadorInvalido', motivo);
    case MarkerAbsent():
    case MarkerValid():
      break;
  }
  final valid = marker is MarkerValid ? marker : null;
  final m = valid?.marker;

  switch (classe) {
    case null:
    case UserDatabaseClass.vazia:
      if (backupPresente) {
        return block('backupSemBanco', 'há backup v0, mas o banco está vazio');
      }
      if (m == null) return const V1CreateDecision();
      if (m.estado == MarkerState.preparando && m.origem == MarkerOrigin.nova) {
        final b = policy.evaluate(m, manualRetry: manualRetry);
        return b == null ? V1CreateDecision(valid) : V1BlockDecision(b);
      }
      return block(
        'bancoPerdido',
        'o marcador (${m.estado.name}/${m.origem.name}) indica uso anterior, '
            'mas o banco está vazio',
      );

    case UserDatabaseClass.v0Completo:
      if (m == null) return const V1MigrateDecision();
      if (m.estado == MarkerState.preparando &&
          m.origem == MarkerOrigin.migracao) {
        if (!backupPresente) {
          return block('backupAusente', 'nova tentativa sem o backup v0');
        }
        final b = policy.evaluate(m, manualRetry: manualRetry);
        return b == null ? V1MigrateDecision(valid) : V1BlockDecision(b);
      }
      return block(
        'v0Inesperado',
        'banco v0 com marcador ${m.estado.name}/${m.origem.name}',
      );

    case UserDatabaseClass.v1Completo:
      if (m == null) return const V1ReconstituteDecision();
      if (m.estado == MarkerState.pronto) return const V1OpenDecision();
      if (m.origem == MarkerOrigin.reconstituido) {
        return block('marcadorIncoerente', 'reconstituido em preparação');
      }
      return V1FinalizeDecision(valid!);

    case UserDatabaseClass.v0Parcial:
    case UserDatabaseClass.desconhecido:
    case UserDatabaseClass.v1Divergente:
    case UserDatabaseClass.naoValidavel:
    case UserDatabaseClass.futura:
    case UserDatabaseClass.versaoInvalida:
    case UserDatabaseClass.ilegivel:
      return block('classe_${classe.name}', 'banco não admitido');
  }
}

// ==========================================================================
// Preparação (orquestração isolada; não ligada ao app)
// ==========================================================================

sealed class V1PreparationResult {
  const V1PreparationResult();
}

/// O v1 está válido e o marcador `pronto` foi gravado e relido: o store
/// pode ser liberado.
class V1Ready extends V1PreparationResult {
  final MarkerOrigin origem;
  final LegacyBudget? budget;
  const V1Ready(this.origem, [this.budget]);

  @override
  String toString() => 'V1Ready(${origem.name}, $budget)';
}

/// Minha Feira bloqueado nesta sessão.
class V1Blocked extends V1PreparationResult {
  final V1Block block;
  const V1Blocked(this.block);

  @override
  String toString() => 'V1Blocked($block)';
}

/// Relógio civil UTC (só para `atualizadoEm`, nunca para decisões).
typedef UtcNow = DateTime Function();

/// Executa o protocolo de preparação v1 **uma vez** (uma tentativa por
/// boot): classificação somente leitura → decisão → backup (migração) →
/// marcador `preparando` → migrador → marcador `pronto`.
///
/// **Isolado:** nada no app o chama nesta etapa. Pressupõe, como o backup,
/// que ninguém mais abre o banco durante a preparação (a coordenação única
/// é da integração).
class UserDatabaseV1Preparation {
  UserDatabaseV1Preparation({
    required this.factory,
    required this.databasePath,
    required this.backupDir,
    required this.markerStore,
    this.editionId = FairEdition.currentId,
    this.policy = const V1AttemptPolicy(),
    this.inspector = const UserDatabaseInspector(),
    UtcNow? now,
    this.migratorFactory,
    this.backupFactory,
  }) : _now = now ?? (() => DateTime.now().toUtc());

  final DatabaseFactory factory;
  final String databasePath;
  final String backupDir;
  final InstallationMarkerStore markerStore;
  final String editionId;
  final V1AttemptPolicy policy;
  final UserDatabaseInspector inspector;
  final UtcNow _now;

  /// Resultado da etapa de recuperação transacional da última [run].
  RecoveryOutcome? lastRecovery;

  /// Substitui o migrador (testes de falha); por padrão, um novo a cada
  /// tentativa.
  final UserDatabaseV1Migrator Function()? migratorFactory;

  /// Substitui o backup (testes de falha).
  final UserDatabaseBackup Function()? backupFactory;

  UserDatabaseV1Migrator _newMigrator() =>
      migratorFactory?.call() ??
      UserDatabaseV1Migrator(
        factory: factory,
        path: databasePath,
        editionId: editionId,
        inspector: inspector,
      );

  UserDatabaseBackup _newBackup() =>
      backupFactory?.call() ??
      UserDatabaseBackup(
        factory: factory,
        sourcePath: databasePath,
        backupDir: backupDir,
      );

  String get _timestamp => _now().toUtc().toIso8601String();

  /// Resultado da limpeza das pastas `tentativa_*` da última [run] que
  /// terminou em [V1Ready] (`null` nas demais).
  StagingCleanupReport? lastCleanup;

  Future<V1PreparationResult> run({bool manualRetry = false}) async {
    lastCleanup = null;
    final result = await _runOnce(manualRetry: manualRetry);
    if (result is V1Ready) {
      // Melhor esforço: nunca muda o resultado da preparação.
      try {
        lastCleanup = await UserDatabaseStagingCleanup(
          backupDir: backupDir,
          markerStore: markerStore,
        ).run();
      } catch (e) {
        lastCleanup = StagingCleanupReport(naoExecutada: 'falhou: $e');
      }
    }
    return result;
  }

  Future<V1PreparationResult> _runOnce({bool manualRetry = false}) async {
    final marker = await markerStore.read();

    // 0. Recuperação transacional pendente (hot journal) vem antes de
    //    qualquer leitura: uma conexão somente leitura não consegue desfazer
    //    a transação interrompida. Nada de backup ou migração com ela
    //    pendente.
    final recovery = await UserDatabaseRecovery(
      factory: factory,
      databasePath: databasePath,
      evidenceParent: markerStore.directory,
      now: _now,
    ).run();
    lastRecovery = recovery;
    switch (recovery) {
      case RecoveryRefused(:final motivo, transitoria: true):
        // Condição passageira (escritor ativo, cópia que falhou): o original
        // não foi aberto com escrita; tenta-se de novo depois.
        return V1Blocked(
          V1Block('recuperacaoAdiada', motivo, manualRetryAllowed: true),
        );
      case RecoveryRefused(:final motivo):
        return V1Blocked(V1Block('journalNaoReconhecido', motivo));
      case RecoveryFailed(:final motivo, :final transitoria):
        return V1Blocked(
          V1Block('recuperacaoFalhou', motivo, manualRetryAllowed: transitoria),
        );
      case RecoveryNotNeeded():
      case RecoveryDone():
        break;
    }

    final (UserDatabaseClass?, V1Block?) classified = await _classify();
    if (classified.$2 != null) return V1Blocked(classified.$2!);
    final classe = classified.$1;

    final bool backupPresente;
    try {
      backupPresente = await FileSystemEntity.type(
            p.join(backupDir, UserDatabaseBackup.containerName),
            followLinks: false,
          ) !=
          FileSystemEntityType.notFound;
    } on IOException catch (e) {
      return V1Blocked(V1Block('leituraFalhou', 'backup ilegível: $e', manualRetryAllowed: true));
    }

    final decision = decideV1Boot(
      classe: classe,
      marker: marker,
      backupPresente: backupPresente,
      manualRetry: manualRetry,
      policy: policy,
    );

    switch (decision) {
      case V1BlockDecision(:final block):
        return V1Blocked(block);
      case V1OpenDecision():
        return V1Ready((marker as MarkerValid).marker.origem);
      case V1FinalizeDecision(marker: final current):
        final m = current.marker;
        return _ready(
          _marker(
            MarkerState.pronto,
            m.origem,
            s0: m.s0,
            tentativas: m.tentativas,
            resultado: MarkerAttemptResult.concluida,
          ),
          current,
          m.origem,
        );
      case V1ReconstituteDecision():
        return _ready(
          _marker(
            MarkerState.pronto,
            MarkerOrigin.reconstituido,
            tentativas: 0,
            resultado: MarkerAttemptResult.concluida,
          ),
          const MarkerAbsent(),
          MarkerOrigin.reconstituido,
        );
      case V1CreateDecision(:final previous):
        return _attempt(
          origem: MarkerOrigin.nova,
          previous: previous,
          expected: previous ?? const MarkerAbsent(),
          s0: null,
          run: (mig) => mig.createNew(),
        );
      case V1MigrateDecision(:final previous):
        return _prepareMigration(previous);
    }
  }

  /// Classificação somente leitura (nunca abre com versão).
  Future<(UserDatabaseClass?, V1Block?)> _classify() async {
    final FileSystemEntityType type;
    try {
      type = await FileSystemEntity.type(databasePath, followLinks: false);
    } on IOException catch (e) {
      return (null, V1Block('leituraFalhou', 'banco ilegível: $e', manualRetryAllowed: true));
    }
    if (type == FileSystemEntityType.notFound) return (null, null);
    if (type != FileSystemEntityType.file) {
      return (null, V1Block('bancoNaoRegular', 'o banco não é arquivo ($type)'));
    }
    final Database ro;
    try {
      ro = await factory.openDatabase(
        databasePath,
        options: UserDatabaseReader.openOptions,
      );
    } catch (e) {
      return (
        null,
        V1Block('leituraFalhou', 'abertura somente leitura falhou: $e', manualRetryAllowed: true),
      );
    }
    UserDatabaseInspection? inspection;
    Object? error;
    try {
      inspection = await inspector.inspect(ro);
    } catch (e) {
      error = e;
    }
    try {
      await ro.close();
    } catch (e) {
      return (null, V1Block('incerto', 'fechamento falhou: $e'));
    }
    if (error != null) {
      return (null, V1Block('leituraFalhou', 'classificação falhou: $error', manualRetryAllowed: true));
    }
    return (inspection!.classe, null);
  }

  Future<V1PreparationResult> _prepareMigration(MarkerValid? previous) async {
    // Pré-validação somente leitura, antes de qualquer escrita (inclusive
    // do backup): um v0 que não pode ser migrado não gera nada.
    final Database ro;
    try {
      ro = await factory.openDatabase(
        databasePath,
        options: UserDatabaseReader.openOptions,
      );
    } catch (e) {
      return V1Blocked(V1Block('leituraFalhou', 'abertura somente leitura falhou: $e', manualRetryAllowed: true));
    }
    V0Prevalidation? pre;
    Object? error;
    try {
      pre = await prevalidateV0(ro);
    } catch (e) {
      error = e;
    }
    try {
      await ro.close();
    } catch (e) {
      return V1Blocked(V1Block('incerto', 'fechamento falhou: $e'));
    }
    if (error != null) {
      return V1Blocked(V1Block('leituraFalhou', 'pré-validação falhou: $error', manualRetryAllowed: true));
    }
    if (!pre!.ok) {
      return V1Blocked(V1Block('preValidacao', pre.violacoes.join('; ')));
    }

    final backup = await _newBackup().run();
    final String s0;
    switch (backup) {
      case StepSucceeded(:final value):
        s0 = value.seal.s0AppSha256;
      case StepRefused(:final motivo):
        return V1Blocked(V1Block('backupRecusado', motivo));
      case StepRetryable(:final motivo):
        return V1Blocked(V1Block('backupFalhou', motivo, manualRetryAllowed: true));
      case StepUncertain(:final motivo):
        return V1Blocked(V1Block('backupIncerto', motivo));
    }
    if (previous != null && previous.marker.s0 != s0) {
      return const V1Blocked(
        V1Block('backupDivergente', 'o backup não é o da tentativa anterior'),
      );
    }

    return _attempt(
      origem: MarkerOrigin.migracao,
      previous: previous,
      expected: previous ?? const MarkerAbsent(),
      s0: s0,
      run: (mig) => mig.migrate(expectedS0AppSha256: s0),
    );
  }

  /// Uma tentativa: `preparando(emAndamento)` → migrador → resultado.
  Future<V1PreparationResult> _attempt({
    required MarkerOrigin origem,
    required MarkerValid? previous,
    required MarkerRead expected,
    required String? s0,
    required Future<V1MigrationOutcome> Function(UserDatabaseV1Migrator) run,
  }) async {
    final prev = previous?.marker;
    final tentativas = (prev?.tentativas ?? 0) + 1;
    final interrupcoes =
        prev?.ultimoResultado == MarkerAttemptResult.emAndamento
        ? prev!.interrupcoesSeguidas + 1
        : 0;

    final started = await markerStore.write(
      _marker(
        MarkerState.preparando,
        origem,
        s0: s0,
        tentativas: tentativas,
        interrupcoes: interrupcoes,
        resultado: MarkerAttemptResult.emAndamento,
      ),
      expected: expected,
    );
    final MarkerValid inProgress;
    switch (started) {
      case MarkerWritten(:final current):
        inProgress = current;
      case MarkerConflict(:final motivo):
        return V1Blocked(V1Block('marcadorConflito', motivo));
      case MarkerWriteFailed(:final motivo):
        // Nada foi aberto em modo gravável.
        return V1Blocked(V1Block('marcadorFalhou', motivo, manualRetryAllowed: true));
    }

    final outcome = await run(_newMigrator());
    switch (outcome) {
      case V1Migrated(:final budget):
        return _ready(
          _marker(
            MarkerState.pronto,
            origem,
            s0: s0,
            tentativas: tentativas,
            resultado: MarkerAttemptResult.concluida,
          ),
          inProgress,
          origem,
          budget,
        );
      case V1MigrationFailed(:final kind, :final codigo, :final detalhe):
        // Melhor esforço: se esta gravação falhar, o próximo boot vê
        // `emAndamento` e trata como interrupção.
        await markerStore.write(
          _marker(
            MarkerState.preparando,
            origem,
            s0: s0,
            tentativas: tentativas,
            resultado: switch (kind) {
              V1FailureKind.estrutural => MarkerAttemptResult.estrutural,
              V1FailureKind.transitoria => MarkerAttemptResult.transitoria,
              V1FailureKind.incerta => MarkerAttemptResult.incerta,
            },
          ),
          expected: inProgress,
        );
        return V1Blocked(
          V1Block(
            codigo,
            detalhe,
            manualRetryAllowed: kind != V1FailureKind.incerta,
          ),
        );
    }
  }

  /// Grava `pronto` e só então libera. Se a gravação falhar, o store **não**
  /// é liberado nesta sessão (o próximo boot finaliza).
  Future<V1PreparationResult> _ready(
    InstallationMarker next,
    MarkerRead expected,
    MarkerOrigin origem, [
    LegacyBudget? budget,
  ]) async {
    final written = await markerStore.write(next, expected: expected);
    return switch (written) {
      MarkerWritten() => V1Ready(origem, budget),
      MarkerConflict(:final motivo) =>
        V1Blocked(V1Block('marcadorConflito', motivo)),
      MarkerWriteFailed(:final motivo) =>
        V1Blocked(V1Block('prontoNaoGravado', motivo, manualRetryAllowed: true)),
    };
  }

  InstallationMarker _marker(
    MarkerState estado,
    MarkerOrigin origem, {
    String? s0,
    required int tentativas,
    int interrupcoes = 0,
    required MarkerAttemptResult resultado,
  }) => InstallationMarker(
    estado: estado,
    origem: origem,
    s0: origem == MarkerOrigin.migracao ? s0 : null,
    tentativas: tentativas,
    interrupcoesSeguidas: interrupcoes,
    ultimoResultado: resultado,
    atualizadoEm: _timestamp,
  );
}
