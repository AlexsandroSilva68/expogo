import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../core/fair_edition.dart';
import 'minha_feira_store.dart';
import 'user_database_backup.dart';
import 'user_database_coordinator.dart';
import 'user_database_marker.dart';
import 'user_database_v1_protocol.dart';

/// Montagem do fluxo v1 do Minha Feira, **ativa** desde a F5.3: o
/// `main.dart` cria o store por aqui:
///
/// ```dart
/// final MinhaFeiraStore _store = MinhaFeiraV1Activation.createStore()..load();
/// ```
///
/// em vez de `MinhaFeiraStore()` (v0). Nada mais muda no app: as telas leem
/// o mesmo [MinhaFeiraStore] e mostram o painel de situação durante a
/// preparação ou num bloqueio.
///
/// `user_database_v1_activation_test` falha se o `main.dart` montar o fluxo
/// por outro caminho, ou se qualquer outro código fora de `lib/data/user/`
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

  /// Pasta dos bancos **por conta**, dentro da pasta de bancos do app.
  static const String accountsDirName = 'contas';

  /// Identificador da conta no nome da pasta: SHA-256 do e-mail
  /// normalizado (minúsculas, sem espaços nas pontas), em hexadecimal. O
  /// e-mail nunca aparece no sistema de arquivos.
  static String accountKey(String email) =>
      sha256.convert(utf8.encode(email.trim().toLowerCase())).toString();

  /// Store v1 **de uma conta**: o mesmo fluxo de [createStore] (preparação,
  /// selo, backup e recuperação), numa pasta só dela
  /// (`<bancos>/contas/<accountKey>/expogo_usuario.db`). Uma conta nunca
  /// lê o banco de outra, e nenhum esquema muda: cada pasta nova nasce
  /// vazia pela própria preparação. O arquivo do aparelho
  /// (`<bancos>/expogo_usuario.db`, de antes das contas) não é aberto nem
  /// alterado.
  static MinhaFeiraStore createStoreForAccount({
    required String accountKey,
    required String editionId,
    Future<String> Function()? databasesDir,
    DatabaseFactory? factory,
  }) {
    assert(RegExp(r'^[0-9a-f]{64}$').hasMatch(accountKey));
    return createStore(
      editionId: editionId,
      factory: factory,
      databasesDir: () async {
        final base = await (databasesDir ?? getDatabasesPath)();
        final dir = Directory(p.join(base, accountsDirName, accountKey));
        await dir.create(recursive: true);
        return dir.path;
      },
    );
  }
}
