import 'package:sqflite/sqflite.dart';

import 'user_database_gate.dart';
import 'user_database_inspector.dart';
import 'user_database_schema.dart';
import 'user_database_snapshot.dart';

/// Retrato de um banco do visitante, lido em modo somente leitura
/// (F5.3.2B2.2a).
///
/// **Só dados, profundamente imutáveis:** não contém nenhuma conexão SQLite
/// (quando ele é devolvido, a conexão já foi fechada) e não compartilha
/// nenhuma coleção mutável com os objetos produzidos pela B1. Todas as listas
/// e mapas, inclusive os aninhados, são **cópias** não modificáveis
/// (ver [UserDatabaseReader.freezeInspection] e
/// [UserDatabaseReader.freezeSnapshot]). Os valores finais são `String`,
/// `int`, `bool`, `null` e [SnapshotValue], todos imutáveis; no S0 da B1 um
/// BLOB já é representado por texto hexadecimal com tipo `blob`, e essa
/// representação é preservada sem conversão.
class UserDatabaseReadCapture {
  /// Classificação (B1). Sempre uma classe admitida
  /// ([UserDatabaseReader.admittedClasses]).
  final UserDatabaseInspection inspection;

  /// Snapshot lógico S0 (B1) — idêntico nas duas capturas.
  final UserDatabaseSnapshot snapshot;

  const UserDatabaseReadCapture({
    required this.inspection,
    required this.snapshot,
  });

  UserDatabaseClass get classe => inspection.classe;
}

/// Faz a classificação de [db] — injetável para testes de falha.
typedef InspectDatabase =
    Future<UserDatabaseInspection> Function(DatabaseExecutor db);

/// Captura o S0 de [db] — injetável para testes de falha.
typedef CaptureSnapshot =
    Future<UserDatabaseSnapshot> Function(DatabaseExecutor db);

/// Leitor **inerte e somente leitura** do banco do visitante (F5.3.2B2.2a).
///
/// - Abre **exclusivamente** com `readOnly: true` e `singleInstance: false`,
///   **sem** `version` e **sem** nenhum callback (`onConfigure`, `onCreate`,
///   `onUpgrade`, `onDowngrade`, `onOpen`): nada que possa alterar o banco.
///   No Android, a abertura somente leitura do sqflite usa um tratamento de
///   corrupção que **não apaga** o arquivo (`sqflite_android` 2.4.3,
///   `Database.openReadOnly()`), ao contrário da abertura gravável.
/// - **Nunca** recorre a uma abertura gravável, nem como contingência: se a
///   leitura somente leitura não for possível (corrupção, journal "quente",
///   WAL que exija recuperação), o resultado é uma recusa.
/// - Reutiliza o classificador e o snapshot da B1, sem alterá-los.
/// - Fecha a conexão em **todos** os caminhos antes de devolver o resultado.
/// - Não está ligado ao app.
///
/// ## Contrato do resultado (`StepResult` da B2.1)
///
/// "Liberação confirmada", aqui, significa que `close()` **terminou sem
/// exceção**. Isso **não** prova a liberação nativa absoluta no Android (o
/// sqflite não a comprova); é o máximo observável pelo Dart.
///
/// - [StepSucceeded] — classe admitida, S0 capturado duas vezes e igual,
///   conexão fechada sem exceção. O valor é um [UserDatabaseReadCapture]:
///   **só dados**, nenhum recurso é transferido. Se usado com o gate, o
///   consumidor pode liberar a entrega com `closeConfirmed: true`.
/// - [StepRefused] — falha **definitiva** (abertura impossível, classe
///   recusada, captura estruturalmente impossível) **e** fechamento sem
///   exceção (ou nenhuma conexão chegou a ser aberta).
/// - [StepRetryable] — falha **recuperável** (as duas capturas divergiram,
///   ou erro de leitura não estrutural) **e** fechamento sem exceção.
/// - [StepUncertain] — o `close()` **lançou**: a liberação não pôde ser
///   confirmada. Nunca é devolvido [StepRefused] ou [StepRetryable] nesse
///   caso, qualquer que fosse o resultado da leitura.
///
/// ## Consistência — premissa, não prova
///
/// A B1 faz várias consultas, e o sqflite **não abre transação** numa
/// conexão somente leitura (`sqflite_common` 2.5.11), então não há snapshot
/// transacional. O leitor captura classificação e S0 **duas vezes** e exige
/// igualdade estrita; divergência é [StepRetryable]. Duas capturas iguais
/// **não provam isolamento**: uma alteração transitória desfeita entre elas
/// passaria despercebida. A leitura assume a **premissa de ausência de
/// escritores concorrentes** (processo e isolate únicos).
class UserDatabaseReader {
  UserDatabaseReader({
    required this.factory,
    InspectDatabase? inspect,
    CaptureSnapshot? capture,
  }) : _inspect = inspect ?? const UserDatabaseInspector().inspect,
       _capture = capture ?? UserDatabaseSnapshot.capture;

  final DatabaseFactory factory;
  final InspectDatabase _inspect;
  final CaptureSnapshot _capture;

  /// Classes para as quais o S0 é capturado e a leitura é aceita.
  static const Set<UserDatabaseClass> admittedClasses = {
    UserDatabaseClass.v0Completo,
    UserDatabaseClass.vazia,
  };

  /// As únicas opções de abertura usadas: somente leitura, sem instância
  /// compartilhada, sem versão e sem callbacks.
  static OpenDatabaseOptions get openOptions =>
      OpenDatabaseOptions(readOnly: true, singleInstance: false);

  /// Lê o banco em [path]. Nunca lança: toda falha vira um [StepResult].
  Future<StepResult<UserDatabaseReadCapture>> read(String path) async {
    final Database db;
    try {
      db = await factory.openDatabase(path, options: openOptions);
    } catch (e) {
      // Nenhuma conexão foi entregue ao Dart: nada a liberar deste lado.
      return StepRefused('abertura somente leitura falhou: $e');
    }

    StepResult<UserDatabaseReadCapture> outcome;
    try {
      outcome = await _readOpen(db);
    } on SnapshotCaptureException catch (e) {
      outcome = StepRefused('captura do S0 impossível: $e');
    } catch (e) {
      outcome = StepRetryable('falha de leitura: $e');
    }

    try {
      await db.close();
    } catch (e) {
      return StepUncertain(
        'fechamento falhou ($e); resultado da leitura descartado: '
        '${_describe(outcome)}',
      );
    }
    return outcome;
  }

  /// Ordem obrigatória: 1ª classificação → classe admitida? → 1ª captura →
  /// 2ª classificação → mesma classe (portanto ainda admitida)? → só então a
  /// 2ª captura → comparação. Uma 2ª classificação divergente devolve
  /// [StepRetryable] **sem** executar a 2ª captura (que poderia nem ser
  /// possível numa estrutura não admitida).
  Future<StepResult<UserDatabaseReadCapture>> _readOpen(Database db) async {
    final first = await _inspect(db);
    if (!admittedClasses.contains(first.classe)) {
      return StepRefused(
        'classe recusada: ${first.classe.name} ${first.motivos}',
      );
    }
    final snapshot1 = await _capture(db);

    final second = await _inspect(db);
    if (second.classe != first.classe) {
      return StepRetryable(
        'classificação divergiu entre as capturas: '
        '${first.classe.name} → ${second.classe.name}',
      );
    }
    final snapshot2 = await _capture(db);

    final comparison = snapshot1.compareWith(snapshot2);
    if (!comparison.equivalente || comparison.toleradas.isNotEmpty) {
      return StepRetryable(
        'S0 divergiu entre as capturas: '
        '${[...comparison.divergencias, ...comparison.toleradas]}',
      );
    }
    return StepSucceeded(
      UserDatabaseReadCapture(
        inspection: freezeInspection(first),
        snapshot: freezeSnapshot(snapshot1),
      ),
    );
  }

  /// Cópia profunda e não modificável de uma classificação da B1: as listas
  /// são copiadas (nenhuma estrutura compartilhada com o original) e os
  /// demais campos são imutáveis por natureza.
  static UserDatabaseInspection freezeInspection(UserDatabaseInspection i) {
    final capability = i.capability;
    return UserDatabaseInspection(
      classe: i.classe,
      motivos: List<String>.unmodifiable(i.motivos),
      userVersion: i.userVersion,
      capability: capability == null
          ? null
          : SqliteCapability(
              capability.major,
              capability.minor,
              capability.patch,
            ),
      comMetadataDaPlataforma: i.comMetadataDaPlataforma,
      tabelasV0: List<String>.unmodifiable(i.tabelasV0),
    );
  }

  /// Cópia profunda e não modificável de um S0 da B1: cada nível de mapa
  /// (tabela → rowid → coluna) e a lista de locales são copiados e
  /// congelados; cada [SnapshotValue] é recriado com o mesmo tipo SQLite e o
  /// mesmo valor canônico.
  static UserDatabaseSnapshot freezeSnapshot(UserDatabaseSnapshot s) {
    return UserDatabaseSnapshot(
      AppSnapshot(
        userVersion: s.app.userVersion,
        schema: Map<String, String?>.unmodifiable(s.app.schema),
        rows: Map<String, Map<int, Map<String, SnapshotValue>>>.unmodifiable({
          for (final table in s.app.rows.entries)
            table.key: Map<int, Map<String, SnapshotValue>>.unmodifiable({
              for (final row in table.value.entries)
                row.key: Map<String, SnapshotValue>.unmodifiable({
                  for (final cell in row.value.entries)
                    cell.key: SnapshotValue(
                      cell.value.sqliteType,
                      cell.value.canonical,
                    ),
                }),
            }),
        }),
      ),
      PlatformSnapshot(
        present: s.plat.present,
        structureValid: s.plat.structureValid,
        locales: List<String?>.unmodifiable(s.plat.locales),
      ),
    );
  }

  static String _describe(StepResult<UserDatabaseReadCapture> r) =>
      switch (r) {
        StepSucceeded() => 'sucesso',
        StepRefused(:final motivo) => 'recusa: $motivo',
        StepRetryable(:final motivo) => 'recuperável: $motivo',
        StepUncertain(:final motivo) => 'incerto: $motivo',
      };
}
