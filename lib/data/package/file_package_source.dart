import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show FileImage, ImageProvider;
import 'package:path/path.dart' as p;

import 'package_source.dart';

/// Um pacote guardado em disco (ADR-F53-001, Fase 4): os arquivos ficam em
/// [root] nos mesmos caminhos relativos que o manifesto declara
/// (`assets/base_espacial/nos.csv`, `assets/map/…png`), como no APK.
class FilePackageSource implements PackageSource {
  const FilePackageSource(this.root);

  final String root;

  File _file(String path) {
    final full = p.normalize(p.join(root, path));
    if (!p.isWithin(root, full)) {
      throw ArgumentError.value(path, 'path', 'fora do pacote');
    }
    return File(full);
  }

  @override
  Future<Uint8List?> read(String path) async {
    final file = _file(path);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  ImageProvider planImage(String path) => FileImage(_file(path));
}
