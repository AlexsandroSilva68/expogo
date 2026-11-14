import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../core/fair_edition.dart';
import '../api/api_client.dart';

/// Uma edição publicada, como o catálogo do backend a anuncia
/// (`GET /api/v1/edicoes`, docs/ExpoGo_Painel_Administrativo.md §6).
class CatalogEdition {
  const CatalogEdition({
    required this.editionId,
    required this.name,
    required this.isDefault,
    required this.packageVersion,
    required this.packageHash,
  });

  final String editionId;
  final String name;
  final bool isDefault;
  final int packageVersion;
  final String packageHash;

  Map<String, Object?> toJson() => {
        'editionId': editionId,
        'nome': name,
        'padrao': isDefault,
        'packageVersion': packageVersion,
        'packageHash': packageHash,
      };
}

/// O catálogo: só edições publicadas (o backend não lista rascunhos nem
/// arquivadas) e a padrão, se houver.
class EditionCatalog {
  const EditionCatalog({required this.defaultId, required this.editions});

  final String? defaultId;
  final List<CatalogEdition> editions;

  CatalogEdition? byId(String id) {
    for (final e in editions) {
      if (e.editionId == id) return e;
    }
    return null;
  }

  static final RegExp _hash = RegExp(r'^[0-9a-f]{64}$');

  /// Confere a resposta inteira: um item malformado invalida o catálogo
  /// (nada pela metade). Lança [FormatException].
  static EditionCatalog parse(Object? json) {
    if (json is! Map) throw const FormatException('catálogo: objeto esperado');
    final list = json['edicoes'];
    if (list is! List || list.length > 50) {
      throw const FormatException('catálogo: lista de edições inválida');
    }
    final editions = <CatalogEdition>[];
    final seen = <String>{};
    for (final item in list) {
      if (item is! Map) throw const FormatException('catálogo: item inválido');
      final id = item['editionId'];
      final name = item['nome'];
      final version = item['packageVersion'];
      final hash = item['packageHash'];
      if (id is! String || !FairEdition.isValidId(id) || !seen.add(id) ||
          name is! String || name.isEmpty || name.length > 120 ||
          version is! int || version < 1 ||
          hash is! String || !_hash.hasMatch(hash) ||
          item['padrao'] is! bool) {
        throw const FormatException('catálogo: edição com campos inválidos');
      }
      editions.add(CatalogEdition(
        editionId: id, name: name, isDefault: item['padrao'] as bool,
        packageVersion: version, packageHash: hash,
      ));
    }
    final def = json['padrao'];
    if (def != null && (def is! String || !seen.contains(def))) {
      throw const FormatException('catálogo: edição padrão inexistente');
    }
    return EditionCatalog(defaultId: def as String?, editions: editions);
  }

  Map<String, Object?> toJson() =>
      {'padrao': defaultId, 'edicoes': [for (final e in editions) e.toJson()]};

  /// Busca o catálogo. Lança [ApiException] (offline: `unavailable`) ou
  /// [FormatException] (resposta recusada).
  static Future<EditionCatalog> fetch(ApiClient client) async =>
      parse(await client.getJson(const ['edicoes'], maxBytes: 128 * 1024));
}

/// A escolha de edição do comprador e o último catálogo conhecido, num
/// arquivo pequeno ao lado dos pacotes (gravação atômica).
///
/// - [manualId]: a edição que o comprador escolheu; `null` = seguir a
///   padrão do catálogo.
/// - [catalog]: o último catálogo recebido, para a tela de edições
///   funcionar offline.
class EditionPreference {
  EditionPreference(this.path);

  final String path;

  String? manualId;
  EditionCatalog? catalog;

  Future<void> load() async {
    try {
      final file = File(path);
      if (!await file.exists()) return;
      final json = jsonDecode(await file.readAsString());
      if (json is! Map) return;
      final manual = json['escolhida'];
      manualId = manual is String && FairEdition.isValidId(manual) ? manual : null;
      final cat = json['catalogo'];
      catalog = cat == null ? null : EditionCatalog.parse(cat);
    } on Object {
      // Arquivo corrompido: volta ao padrão (nada de dados do visitante aqui).
      manualId = null;
      catalog = null;
    }
  }

  Future<void> save() async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.${Random().nextInt(1 << 32)}.tmp');
    await tmp.writeAsString(jsonEncode({'escolhida': manualId, 'catalogo': catalog?.toJson()}),
        flush: true);
    await tmp.rename(file.path);
  }

  /// A edição que o app deve usar: a escolhida (se ainda publicada), senão
  /// a padrão do catálogo, senão [fallback] (a ativa).
  String targetEdition(String fallback) {
    final cat = catalog;
    if (cat == null) return manualId ?? fallback;
    if (manualId != null && cat.byId(manualId!) != null) return manualId!;
    return cat.defaultId ?? fallback;
  }
}
