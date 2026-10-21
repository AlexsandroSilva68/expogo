import 'package:sqflite/sqflite.dart';

import 'sqlite_catalog_capture.dart';
import 'sqlite_text_bytes_capture.dart';
import 'user_database_gate.dart';
import 'user_database_inspector.dart';
import 'user_database_materializer.dart';
import 'user_database_reader.dart';
import 'user_database_schema.dart';
import 'user_database_snapshot.dart';

/// Captura **consistente** da origem do backup (F5.3.2B2.2b-5).
///
/// Uma única conexão somente leitura ([UserDatabaseReader.openOptions]) e
/// um `BEGIN` **diferido explícito**: classificação, S0, catálogo e bytes de
/// TEXT são lidos dentro da mesma transação de leitura, portanto da mesma
/// visão confirmada do banco (no modo rollback journal, o lock SHARED fica
/// mantido até o fim; no WAL, vale o snapshot de leitura). Depois vêm
/// `ROLLBACK` e fechamento, em todos os caminhos.
///
/// O `db.transaction()` do sqflite não serve: em conexão somente leitura ele
/// não abre transação SQLite nenhuma. Se o `BEGIN` falhar, a captura é
/// **recusada**; nunca continua com leituras independentes.
///
/// **Limites:**
/// - a consistência é a do instante da primeira leitura; não impede que
///   alguém escreva depois. A exclusão de escritores (o `MinhaFeiraStore`)
///   é da integração;
/// - **validada só no SQLite FFI.** No Android, o `BEGIN` cru é convertido
///   pelo framework em `BEGIN EXCLUSIVE` e pode falhar numa conexão
///   somente leitura (pendente de H8). Nesse caso esta função recusa.
///
/// Resultados: [StepRefused] (abertura, `BEGIN`, classe diferente de
/// `v0Completo` ou S0 impossível); [StepRetryable] (falha de leitura ou de
/// `ROLLBACK`, com a conexão fechada); [StepUncertain] (fechamento lançou —
/// prioridade sobre qualquer outro resultado).
Future<StepResult<MaterializationSource>> captureConsistentSource(
  DatabaseFactory factory,
  String sourcePath,
) async {
  final Database db;
  try {
    db = await factory.openDatabase(
      sourcePath,
      options: UserDatabaseReader.openOptions,
    );
  } catch (e) {
    // Nenhuma conexão foi entregue ao Dart: nada a liberar deste lado.
    return StepRefused('abertura somente leitura falhou: $e');
  }

  StepResult<MaterializationSource> outcome;
  var begun = false;
  try {
    await db.execute('BEGIN');
    begun = true;
    outcome = await _captureInTransaction(db);
  } on SnapshotCaptureException catch (e) {
    outcome = StepRefused('captura do S0 impossível: $e');
  } catch (e) {
    outcome = begun
        ? StepRetryable('falha de leitura na transação: $e')
        : StepRefused('transação de leitura indisponível: $e');
  }

  if (begun) {
    try {
      await db.execute('ROLLBACK');
    } catch (e) {
      // O fechamento abaixo ainda solta a conexão; a captura é descartada.
      outcome = StepRetryable('ROLLBACK falhou; captura descartada: $e');
    }
  }

  try {
    await db.close();
  } catch (e) {
    return StepUncertain('fechamento da origem falhou: $e');
  }
  return outcome;
}

Future<StepResult<MaterializationSource>> _captureInTransaction(
  Database db,
) async {
  final inspection = await const UserDatabaseInspector().inspect(db);
  if (inspection.classe != UserDatabaseClass.v0Completo) {
    return StepRefused(
      'classe ${inspection.classe.name} não admite backup v0 '
      '${inspection.motivos}',
    );
  }
  final snapshot = await UserDatabaseSnapshot.capture(db);
  final catalog = await const SqliteCatalogCapture().capture(db);
  final textBytes = await const SqliteTextBytesCapture().capture(
    db,
    tables: snapshot.app.rows.keys,
  );
  return StepSucceeded(
    MaterializationSource(
      capture: UserDatabaseReadCapture(
        inspection: UserDatabaseReader.freezeInspection(inspection),
        snapshot: UserDatabaseReader.freezeSnapshot(snapshot),
      ),
      catalog: catalog,
      textBytes: textBytes,
    ),
  );
}
