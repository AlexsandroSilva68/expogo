import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AssetImage, ImageProvider;

/// Origem dos arquivos de um pacote espacial (ADR-F53-001, Fase 2).
///
/// Lida com **bytes efetivos**, pelos caminhos declarados no manifesto
/// (`arquivos[].caminho`, `planta.arquivo`): quem consome não monta caminho
/// nenhum. Hoje só existe o pacote embutido no APK ([BundledPackageSource]);
/// uma origem baixada (fases seguintes) implementa a mesma interface, com os
/// seus próprios caminhos.
abstract interface class PackageSource {
  /// Bytes do arquivo do pacote em [path], ou `null` se ele não existir.
  Future<Uint8List?> read(String path);

  /// Imagem da planta em [path], para o Flutter desenhar. Cada origem decide
  /// como entregá-la (asset embutido, arquivo local…).
  ImageProvider planImage(String path);
}

/// O pacote embutido no APK: os assets declarados no `pubspec.yaml`.
///
/// É o único lugar que sabe que o pacote é um conjunto de assets Flutter: o
/// [planImage] devolve um [AssetImage] do caminho declarado, sem que telas
/// ou domínio conheçam esse caminho.
class BundledPackageSource implements PackageSource {
  const BundledPackageSource({this.bundle});

  /// Bundle dos assets; `null` usa o `rootBundle` do app.
  final AssetBundle? bundle;

  AssetBundle get _assets => bundle ?? rootBundle;

  @override
  Future<Uint8List?> read(String path) async {
    try {
      final data = await _assets.load(path);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } on FlutterError {
      // Asset ausente do APK (a planta é local e opcional em
      // desenvolvimento; ver `assets/map/README.md`).
      return null;
    }
  }

  @override
  ImageProvider planImage(String path) =>
      AssetImage(path, bundle: bundle);
}
