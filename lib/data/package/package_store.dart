import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'active_revision.dart';
import 'file_package_source.dart';
import 'package_manifest.dart';
import 'package_source.dart';
import 'spatial_package.dart';

/// Armazém local de pacotes espaciais completos (ADR-F53-001, Fase 4).
///
/// ```
/// <root>/
///   revisoes/<packageHash>/   pacotes completos (manifesto, 6 CSVs, planta)
///   preparando/<temporário>/  preparação em andamento (nunca lida)
///   pendente                  packageHash do pacote preparado a ativar
///   falhas/<instante>.json    ativações recusadas (registro)
/// ```
///
/// - **Atomicidade dos arquivos:** um pacote só aparece em `revisoes/`
///   depois de copiado e conferido em `preparando/`, por `rename` da pasta
///   inteira; a marca `pendente` é gravada num temporário e renomeada. Um
///   encerramento no meio deixa só resíduo em `preparando/`, removido no
///   boot seguinte, sem efeito sobre a revisão ativa.
/// - **Pacote preparado ≠ revisão ativa:** preparar só grava arquivos e a
///   marca. A ativação é do boot (`NavigationSessionController`), com os
///   dados e o registro numa transação do `expogo.db`.
/// - **Validação:** a mesma de sempre (`verifyPackage`, `SpatialPackage`).
///   Nada é revalidado por outro caminho.
/// Situação de um pacote no armazém ([PackageStore.stateOf]).
enum StoredPackageState {
  /// É a revisão ativa.
  active,

  /// Preparado e marcado para o próximo boot.
  pending,

  /// A ativação foi recusada (registro em `falhas/`): não é tentado de novo.
  rejected,

  /// Validado e guardado em `revisoes/`, sem marca: preparação interrompida
  /// antes da marca, ou cópia de uma revisão anterior.
  stored,

  /// Não está no armazém.
  absent,
}

class PackageStore {
  PackageStore(this.root);

  final String root;

  String get _revisions => p.join(root, 'revisoes');
  String get _staging => p.join(root, 'preparando');
  String get _failures => p.join(root, 'falhas');
  File get _pendingFile => File(p.join(root, 'pendente'));

  /// Origem da revisão [packageHash] guardada, ou `null` se não houver.
  PackageSource? sourceFor(String packageHash) {
    final dir = Directory(p.join(_revisions, packageHash));
    return dir.existsSync() ? FilePackageSource(dir.path) : null;
  }

  /// Prepara o pacote de [source] para ativação no próximo boot seguro:
  /// conferência **completa** (integridade, planta obrigatória,
  /// compatibilidade e as regras espaciais pelo carregador do app), cópia
  /// para `preparando/`, nova conferência da cópia, publicação em
  /// `revisoes/` e marca `pendente`. Não toca no `expogo.db` nem na revisão
  /// ativa. Lança [SpatialPackageException] se o pacote não servir.
  Future<ActiveRevision> prepare(
    PackageSource source, {
    required int appVersionCode,
    required int supportedSchema,
  }) async {
    final files = await _readAll(source);
    final manifest = PackageManifest.parse(utf8.decode(files[kManifestPath]!));
    final deep = verifyPackage(
      manifest,
      files: {
        for (final f in manifest.arquivos)
          if (files[f.caminho] != null) f.caminho: files[f.caminho]!,
      },
      planBytes: files[manifest.planta.arquivo],
      appVersionCode: appVersionCode,
      supportedSchema: supportedSchema,
    );
    if (!deep.isValid) throw SpatialPackageException(deep.problems);
    final package = await _publish(files, appVersionCode, supportedSchema);
    await _writeAtomically(_pendingFile, package.packageHash);
    return package.revision;
  }

  /// Guarda uma cópia completa de [source] em `revisoes/` (se ainda não
  /// houver), para que a revisão continue recuperável depois de o APK que a
  /// trouxe ser substituído. Não altera a marca nem a revisão ativa.
  Future<void> retain(
    PackageSource source, {
    required int appVersionCode,
    required int supportedSchema,
  }) async {
    final files = await _readAll(source);
    await _publish(files, appVersionCode, supportedSchema);
  }

  /// packageHash marcado como pendente, ou `null`.
  /// O hash da cópia guardada mais nova de [editionId] (maior
  /// `packageVersion`, sem as recusadas), ou `null`. Lê só os manifestos
  /// das cópias; a integridade é conferida de novo ao abrir o pacote.
  Future<String?> latestStoredOf(String editionId) async {
    final dir = Directory(_revisions);
    if (!await dir.exists()) return null;
    String? best;
    var bestVersion = -1;
    await for (final entry in dir.list()) {
      if (entry is! Directory) continue;
      final hash = p.basename(entry.path);
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hash) || await wasRejected(hash)) continue;
      try {
        final manifest = PackageManifest.parse(
            await File(p.join(entry.path, kManifestPath)).readAsString());
        if (manifest.editionId == editionId && manifest.packageVersion > bestVersion) {
          best = hash;
          bestVersion = manifest.packageVersion;
        }
      } on Object {
        continue; // cópia ilegível: ignorada (nunca escolhida)
      }
    }
    return best;
  }

  Future<String?> pendingHash() async {
    if (!await _pendingFile.exists()) return null;
    final value = (await _pendingFile.readAsString()).trim();
    return RegExp(r'^[0-9a-f]{64}$').hasMatch(value) ? value : null;
  }

  /// Situação do pacote [packageHash] neste armazém, contra a revisão ativa
  /// ([activeHash]). A pasta em `revisoes/` sozinha **não** quer dizer
  /// recusa: a preparação pode ter sido interrompida entre publicar a pasta
  /// e gravar a marca `pendente` ([StoredPackageState.stored]); só um
  /// registro em `falhas/` é recusa.
  Future<StoredPackageState> stateOf(String packageHash, {String? activeHash}) async {
    if (packageHash == activeHash) return StoredPackageState.active;
    if (await pendingHash() == packageHash) return StoredPackageState.pending;
    if (await wasRejected(packageHash)) return StoredPackageState.rejected;
    return sourceFor(packageHash) != null
        ? StoredPackageState.stored
        : StoredPackageState.absent;
  }

  /// Se a ativação de [packageHash] já foi recusada (registro em `falhas/`).
  Future<bool> wasRejected(String packageHash) async {
    final dir = Directory(_failures);
    if (!await dir.exists()) return false;
    await for (final entry in dir.list()) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      try {
        final record = jsonDecode(await entry.readAsString());
        if (record is Map && record['packageHash'] == packageHash) return true;
      } on FormatException {
        continue; // registro ilegível: não prova recusa deste pacote
      }
    }
    return false;
  }

  Future<void> clearPending() async {
    if (await _pendingFile.exists()) await _pendingFile.delete();
  }

  /// Retira a marca de um pacote cuja ativação foi recusada e registra o
  /// motivo. O pacote fica em `revisoes/` (evidência); não volta a ser
  /// tentado sem uma nova preparação.
  Future<void> failPending(String packageHash, Object reason) async {
    await Directory(_failures).create(recursive: true);
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '');
    await _writeAtomically(
      File(p.join(_failures, '$stamp.json')),
      const JsonEncoder.withIndent('  ').convert({
        'packageHash': packageHash,
        'motivo': '$reason',
      }),
    );
    await clearPending();
  }

  /// Remove o resíduo de preparações interrompidas.
  Future<void> cleanStaging() async {
    final dir = Directory(_staging);
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<Map<String, List<int>?>> _readAll(PackageSource source) async {
    final raw = await source.read(kManifestPath);
    if (raw == null) {
      throw const SpatialPackageException(['manifesto ausente: $kManifestPath']);
    }
    final PackageManifest manifest;
    try {
      manifest = PackageManifest.parse(utf8.decode(raw));
    } on PackageManifestException catch (e) {
      throw SpatialPackageException(e.problems);
    }
    return {
      kManifestPath: raw,
      for (final f in manifest.arquivos) f.caminho: await source.read(f.caminho),
      manifest.planta.arquivo: await source.read(manifest.planta.arquivo),
    };
  }

  /// Copia para `preparando/`, confere a cópia com [SpatialPackage.open] e
  /// publica em `revisoes/<packageHash>` por `rename`. Já publicado: nada a
  /// fazer.
  Future<SpatialPackage> _publish(
    Map<String, List<int>?> files,
    int appVersionCode,
    int supportedSchema,
  ) async {
    await Directory(_staging).create(recursive: true);
    await Directory(_revisions).create(recursive: true);
    final work = p.join(_staging, _randomName());
    try {
      for (final entry in files.entries) {
        final bytes = entry.value;
        if (bytes == null) continue; // a conferência abaixo reprova
        final file = File(p.join(work, entry.key));
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes, flush: true);
      }
      final package = await SpatialPackage.open(
        FilePackageSource(work),
        appVersionCode: appVersionCode,
        supportedSchema: supportedSchema,
      );
      final target = Directory(p.join(_revisions, package.packageHash));
      if (await target.exists()) {
        await Directory(work).delete(recursive: true);
      } else {
        await Directory(work).rename(target.path);
      }
      return package;
    } catch (_) {
      final dir = Directory(work);
      if (await dir.exists()) await dir.delete(recursive: true);
      rethrow;
    }
  }

  static Future<void> _writeAtomically(File file, String content) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(content, flush: true);
    await tmp.rename(file.path);
  }

  static String _randomName() {
    final r = Random.secure();
    return List.generate(8, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}
