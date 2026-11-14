import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../package/active_revision.dart';
import '../package/file_package_source.dart';
import '../package/package_manifest.dart';
import '../package/package_store.dart';
import '../package/spatial_package.dart';
import 'package_server_client.dart';

/// Estado da atualização dos dados da feira, para a indicação discreta.
enum PackageUpdateState {
  /// Sincronização desligada (sem servidor configurado) ou ainda não rodou.
  idle,
  checking,

  /// Revisão nova encontrada: baixando, conferindo e preparando.
  preparing,

  /// Preparada: será aplicada na próxima abertura do app.
  prepared,

  /// Aplicada neste boot (a preparada numa abertura anterior).
  applied,
  upToDate,

  /// Servidor fora do ar ou sem rede: a revisão local continua.
  unavailable,

  /// Recusada (pacote inválido, versão em conflito…): os dados atuais
  /// continuam.
  failed,
}

/// Resultado de uma verificação ([PackageUpdater.check]).
enum PackageUpdateOutcome {
  noPublication,
  upToDate,
  alreadyPending,
  otherEdition,
  olderVersion,
  sameVersionConflict,
  previouslyRejected,
  prepared,
  unavailable,
  invalid,
}

/// Sincronização do pacote espacial com a retaguarda (ADR-F53-001, Fase 8).
///
/// Só **prepara**: consulta a revisão publicada, decide pelas regras abaixo,
/// baixa o pacote completo para `<armazém>/baixando/` (conferindo tamanho e
/// SHA-256 de cada arquivo contra o manifesto, cujo hash é o `packageHash`
/// anunciado) e o entrega ao [PackageStore.prepare], a mesma validação e a
/// mesma marca `pendente` da Fase 4. A ativação continua sendo só a do boot
/// seguro (`NavigationSessionController.initialize`): nada aqui toca o
/// `expogo.db`, a revisão em uso, a rota ou o banco do visitante.
///
/// Regras, contra a revisão ativa:
/// - mesmo pacote: nada; já pendente: nada (não prepara de novo);
/// - outra edição: nada (sem troca automática);
/// - versão menor: nada (sem rebaixar); mesma versão com outro hash:
///   recusado;
/// - um pacote já guardado e não pendente (recusado numa ativação anterior,
///   ver `falhas/`): não é tentado de novo;
/// - versão maior: baixa, confere e prepara.
///
/// Uma falha (rede, conteúdo, validação) nunca é propagada: vira estado, e a
/// revisão local continua. A pasta de download é sempre removida.
class PackageUpdater extends ChangeNotifier {
  PackageUpdater({
    required this.client,
    required this.store,
    required this.editionId,
    this.allowEditionChange = false,
    required this.appVersionCode,
    required this.supportedSchema,
    PackageUpdateState initialState = PackageUpdateState.idle,
  }) : _state = initialState;

  final PackageServerClient client;
  final PackageStore store;

  /// Edição consultada: a ativa ou, numa troca pedida pelo comprador, a
  /// escolhida.
  final String editionId;

  /// [editionId] é outra edição, escolhida pelo comprador: o pacote dela é
  /// preparado para a troca no próximo boot seguro (as versões não são
  /// comparadas com a ativa, que é de outra edição).
  final bool allowEditionChange;
  final int appVersionCode;
  final int supportedSchema;

  PackageUpdateState _state;
  PackageUpdateState get state => _state;

  PackageUpdateOutcome? _lastOutcome;
  PackageUpdateOutcome? get lastOutcome => _lastOutcome;

  /// Motivo técnico da última falha (diagnóstico, não para a tela).
  String? _detail;
  String? get detail => _detail;

  Future<PackageUpdateOutcome>? _running;

  String get _downloads => p.join(store.root, 'baixando');

  void _set(PackageUpdateState state) {
    if (_state == state) return;
    _state = state;
    notifyListeners();
  }

  /// Verifica e, se for o caso, prepara a revisão publicada. Chamadas
  /// simultâneas recebem a mesma verificação. O estado [PackageUpdateState.applied]
  /// deste boot é mantido quando não há nada novo.
  Future<PackageUpdateOutcome> check(ActiveRevision active) =>
      _running ??= _check(active).whenComplete(() => _running = null);

  Future<PackageUpdateOutcome> _check(ActiveRevision active) async {
    final applied = _state == PackageUpdateState.applied;
    _set(PackageUpdateState.checking);
    PackageUpdateOutcome outcome;
    try {
      outcome = await _decideAndPrepare(active);
    } on Object catch (e) {
      _detail = '$e';
      outcome = PackageUpdateOutcome.invalid;
    }
    _lastOutcome = outcome;
    _set(switch (outcome) {
      PackageUpdateOutcome.prepared ||
      PackageUpdateOutcome.alreadyPending => PackageUpdateState.prepared,
      PackageUpdateOutcome.unavailable => PackageUpdateState.unavailable,
      PackageUpdateOutcome.invalid ||
      PackageUpdateOutcome.sameVersionConflict => PackageUpdateState.failed,
      _ => applied ? PackageUpdateState.applied : PackageUpdateState.upToDate,
    });
    return outcome;
  }

  Future<PackageUpdateOutcome> _decideAndPrepare(ActiveRevision active) async {
    final PublishedRevisionInfo? info;
    try {
      info = await client.fetchPublished(editionId);
    } on PackageServerException catch (e) {
      _detail = e.message;
      return e.unavailable ? PackageUpdateOutcome.unavailable : PackageUpdateOutcome.invalid;
    }
    if (info == null) return PackageUpdateOutcome.noPublication;
    final switching = info.editionId != active.editionId;
    if (switching && !(allowEditionChange && info.editionId == editionId)) {
      return PackageUpdateOutcome.otherEdition;
    }
    final stored = await store.stateOf(info.packageHash, activeHash: active.packageHash);
    if (stored == StoredPackageState.active) return PackageUpdateOutcome.upToDate;
    if (stored == StoredPackageState.pending) return PackageUpdateOutcome.alreadyPending;
    if (!switching && info.packageVersion < active.packageVersion) {
      return PackageUpdateOutcome.olderVersion;
    }
    if (!switching && info.packageVersion == active.packageVersion) {
      _detail = 'versão ${info.packageVersion} publicada com outro conteúdo';
      return PackageUpdateOutcome.sameVersionConflict;
    }
    if (stored == StoredPackageState.rejected) return PackageUpdateOutcome.previouslyRejected;

    _set(PackageUpdateState.preparing);
    final work = Directory(p.join(_downloads, _randomName()));
    try {
      if (stored == StoredPackageState.stored) {
        // Preparação interrompida entre publicar a pasta e gravar a marca:
        // a cópia guardada é conferida de novo e marcada, sem baixar.
        await store.prepare(
          store.sourceFor(info.packageHash)!,
          appVersionCode: appVersionCode,
          supportedSchema: supportedSchema,
        );
        return PackageUpdateOutcome.prepared;
      }
      await _clearDownloads();
      await _download(info, work.path);
      await store.prepare(
        FilePackageSource(work.path),
        appVersionCode: appVersionCode,
        supportedSchema: supportedSchema,
      );
      return PackageUpdateOutcome.prepared;
    } on PackageServerException catch (e) {
      _detail = e.message;
      return e.unavailable ? PackageUpdateOutcome.unavailable : PackageUpdateOutcome.invalid;
    } on SpatialPackageException catch (e) {
      _detail = e.problems.join('; ');
      return PackageUpdateOutcome.invalid;
    } on PackageManifestException catch (e) {
      _detail = e.problems.join('; ');
      return PackageUpdateOutcome.invalid;
    } on FileSystemException catch (e) {
      _detail = e.message;
      return PackageUpdateOutcome.invalid;
    } on Object catch (e) {
      // Qualquer outra falha (conteúdo malformado, erro inesperado): a
      // revisão ativa continua; nunca uma Future com erro sem tratamento.
      _detail = '$e';
      return PackageUpdateOutcome.invalid;
    } finally {
      await _clearDownloads();
    }
  }

  /// Baixa o pacote [info] para [root]: o manifesto (conferido pelo próprio
  /// `packageHash`) e, por ele, os 6 CSVs e a planta.
  Future<void> _download(PublishedRevisionInfo info, String root) async {
    final hash = info.packageHash;
    final manifestBytes = await client.fetchManifest(hash);
    final String text;
    try {
      text = utf8.decode(manifestBytes);
    } on FormatException {
      throw const PackageServerException('manifesto não é UTF-8 válido');
    }
    final manifest = PackageManifest.parse(text);
    if (manifest.editionId != info.editionId || manifest.packageVersion != info.packageVersion) {
      throw const PackageServerException('manifesto diverge do índice publicado');
    }
    final entries = [
      for (final f in manifest.arquivos) (f.caminho, f.bytes, f.sha256Hex),
      (manifest.planta.arquivo, manifest.planta.bytes, manifest.planta.sha256Hex),
    ];
    final total = manifestBytes.length + entries.fold<int>(0, (s, e) => s + e.$2);
    if (total > client.config.maxTotalBytes) {
      throw const PackageServerException('pacote acima do limite de tamanho');
    }
    await _write(root, kManifestPath, manifestBytes);
    for (final (path, bytes, sha) in entries) {
      final data = await client.fetchFile(hash, path, expectedBytes: bytes, expectedSha256: sha);
      await _write(root, path, data);
    }
  }

  static Future<void> _write(String root, String path, List<int> data) async {
    if (!isPackagePath(path)) {
      throw PackageServerException('caminho fora do contrato do pacote: $path');
    }
    final file = File(p.join(root, path));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data, flush: true);
  }

  /// Remove os downloads; uma falha na limpeza não muda o resultado (o
  /// resíduo é removido na próxima verificação).
  Future<void> _clearDownloads() async {
    try {
      final dir = Directory(_downloads);
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException catch (e) {
      _detail ??= 'limpeza do download: ${e.message}';
    }
  }

  static String _randomName() {
    final r = Random.secure();
    return List.generate(8, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  /// SHA-256 em hexadecimal (exposto para testes).
  @visibleForTesting
  static String sha256Hex(List<int> data) => sha256.convert(data).toString();
}
