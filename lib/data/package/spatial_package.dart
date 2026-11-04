import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/widgets.dart' show ImageProvider;

import '../../domain/map/map_frame.dart';
import '../../domain/spatial/spatial_coordinate_transform.dart';
import 'active_revision.dart';
import 'package_manifest.dart';
import 'package_source.dart';

/// O pacote espacial aberto e conferido (ADR-F53-001, Fase 2): o manifesto
/// e o que os consumidores tiram dele.
///
/// - **Quadro da planta:** [frameFor] (largura × altura do manifesto).
/// - **Imagem da planta:** [planImage], da própria origem. A planta
///   declarada no manifesto é obrigatória: sem ela o pacote não abre.
///   Desenhar só o traçado continua possível quando a tela recebe `null`
///   (testes de interface).
/// - **Regras locais:** [standSideUnverifiedNodeIds].
///
/// A leitura dos CSVs para a importação continua com o `BaseEspacialLoader`
/// (pela mesma [PackageSource]); o fingerprint e as regras de reimportação
/// não mudam nesta fase.
class SpatialPackage {
  const SpatialPackage._(this.manifest, this.planImage, this.packageHash);

  final PackageManifest manifest;

  /// Identidade do pacote completo: SHA-256 dos bytes do manifesto conferido
  /// (que fixa o hash e o tamanho de cada CSV e da planta). Não é o
  /// fingerprint da reimportação espacial (só os 6 CSVs).
  final String packageHash;

  /// A revisão que este pacote validado ativaria (Fase 3).
  ActiveRevision get revision => ActiveRevision(
        editionId: manifest.editionId,
        packageVersion: manifest.packageVersion,
        packageHash: packageHash,
        planSha256: manifest.planta.sha256Hex,
      );

  /// Imagem da planta conferida (nunca `null` num pacote aberto).
  final ImageProvider? planImage;

  bool get hasPlan => planImage != null;

  /// Pontos de aproximação cujo lado do stand não é afirmado
  /// (`regrasLocais.pontosLadoNaoConfirmado`).
  Set<String> get standSideUnverifiedNodeIds =>
      Set.unmodifiable(manifest.pontosLadoNaoConfirmado);

  /// Referencial do mapa: o quadro declarado da planta com a transformação
  /// da base carregada.
  MapFrame frameFor(SpatialCoordinateTransform transform) => MapFrame(
        width: manifest.planta.largura.toDouble(),
        height: manifest.planta.altura.toDouble(),
        transform: transform,
      );

  /// Lê o manifesto e os arquivos de [source] e confere a integridade:
  /// inventário, bytes, SHA-256, planta **obrigatória** (bytes, SHA-256 e
  /// dimensões da imagem) e compatibilidade com o app. Lança
  /// [SpatialPackageException] em qualquer divergência, inclusive planta
  /// ausente; nada é gravado.
  static Future<SpatialPackage> open(
    PackageSource source, {
    required int appVersionCode,
    required int supportedSchema,
  }) async {
    final raw = await source.read(kManifestPath);
    if (raw == null) {
      throw const SpatialPackageException(['manifesto ausente: $kManifestPath']);
    }
    final PackageManifest manifest;
    try {
      manifest = PackageManifest.parse(utf8.decode(raw));
    } on PackageManifestException catch (e) {
      throw SpatialPackageException(e.problems);
    } on FormatException catch (e) {
      throw SpatialPackageException(['manifesto não é UTF-8 válido: ${e.message}']);
    }
    final files = <String, List<int>>{};
    for (final entry in manifest.arquivos) {
      final bytes = await source.read(entry.caminho);
      if (bytes != null) files[entry.caminho] = bytes;
    }
    final planBytes = await source.read(manifest.planta.arquivo);
    final verification = verifyPackage(
      manifest,
      files: files,
      planBytes: planBytes,
      appVersionCode: appVersionCode,
      supportedSchema: supportedSchema,
      requirePlan: true,
      deep: false,
    );
    if (!verification.isValid) {
      throw SpatialPackageException(verification.problems);
    }
    return SpatialPackage._(
      manifest,
      planBytes == null ? null : source.planImage(manifest.planta.arquivo),
      sha256.convert(raw).toString(),
    );
  }
}

class SpatialPackageException implements Exception {
  const SpatialPackageException(this.problems);

  final List<String> problems;

  @override
  String toString() =>
      'Pacote espacial inválido:\n${problems.map((p) => '- $p').join('\n')}';
}
