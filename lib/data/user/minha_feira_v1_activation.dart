import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../core/fair_edition.dart';
import 'minha_feira_store.dart';
import 'user_database_backup.dart';
import 'user_database_coordinator.dart';
import 'user_database_marker.dart';
import 'user_database_v1_protocol.dart';

/// Montagem do fluxo v1 do Minha Feira, **preparada e não usada**.
///
/// A ativação, quando autorizada, troca no `main.dart`:
///
/// ```dart
/// final MinhaFeiraStore _store = MinhaFeiraStore()..load();
/// ```
///
/// por:
///
/// ```dart
/// final MinhaFeiraStore _store = MinhaFeiraV1Activation.createStore()..load();
/// ```
///
/// Nada mais muda no app: as telas leem o mesmo [MinhaFeiraStore] e mostram
/// o painel de situação durante a preparação ou num bloqueio.
///
/// Enquanto a ativação não for autorizada, `user_database_v1_activation_test`
/// falha se o `main.dart` (ou qualquer código fora de `lib/data/user/`)
/// referenciar esta classe.
class MinhaFeiraV1Activation {
  const MinhaFeiraV1Activation._();

  /// Store v1 da edição ativa ([FairEdition.currentId]). A preparação (e a
  /// migração, se houver um v0) só acontece no primeiro [MinhaFeiraStore.load],
  /// pelo coordenador único criado aqui.
  ///
  /// [databasesDir] e [factory] existem para os testes (pasta temporária e
  /// FFI); o padrão é a pasta de bancos do app e o sqflite do aparelho.
  static MinhaFeiraStore createStore({
    Future<String> Function()? databasesDir,
    DatabaseFactory? factory,
    String editionId = FairEdition.currentId,
  }) {
    UserDatabaseCoordinator? coordinator;
    Future<UserDatabaseCoordinator> coordinatorOnce() async {
      if (coordinator != null) return coordinator!;
      final dir = await (databasesDir ?? getDatabasesPath)();
      final f = factory ?? databaseFactory;
      return coordinator ??= UserDatabaseCoordinator.forPreparation(
        UserDatabaseV1Preparation(
          factory: f,
          databasePath: p.join(dir, MinhaFeiraStore.fileName),
          backupDir: dir,
          markerStore: InstallationMarkerStore(
            p.join(dir, UserDatabaseBackup.stagingParentName),
          ),
          editionId: editionId,
        ),
      );
    }

    return MinhaFeiraStore.v1(
      editionId: editionId,
      openPrepared: ({bool manualRetry = false}) async =>
          (await coordinatorOnce()).open(manualRetry: manualRetry),
    );
  }
}
