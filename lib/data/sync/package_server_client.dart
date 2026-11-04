import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;

import '../package/package_manifest.dart';

/// Endereço e limites da consulta pública de pacotes (ADR-F53-001, Fase 8).
///
/// O endereço vem do ambiente de build (`--dart-define=EXPOGO_SYNC_URL=…`).
/// Sem ele, a sincronização fica desligada e o app usa só a revisão local.
/// Em release, só HTTPS; HTTP só em desenvolvimento e só para o próprio
/// computador (`localhost`, `127.0.0.1`, `10.0.2.2` do emulador).
class PackageServerConfig {
  PackageServerConfig._(this.baseUrl, this.timeout, this.totalTimeout, this.maxFileBytes,
      this.maxTotalBytes);

  /// Endereço base, sem consulta nem fragmento (ex.: `https://painel.exemplo`).
  final Uri baseUrl;

  /// Limite de cada etapa de uma requisição (conexão, resposta, leitura).
  final Duration timeout;

  /// Limite de uma requisição inteira, do pedido ao último byte: um
  /// servidor que entrega aos poucos (ou nunca termina uma resposta
  /// recusada) não segura a sincronização.
  final Duration totalTimeout;

  /// Limite de um arquivo e do pacote inteiro (a planta tem ~1,2 MB).
  final int maxFileBytes;
  final int maxTotalBytes;

  static const String environmentKey = 'EXPOGO_SYNC_URL';
  static const _localHosts = {'localhost', '127.0.0.1', '10.0.2.2'};

  /// A configuração do build, ou `null` (sincronização desligada).
  static PackageServerConfig? fromEnvironment() {
    const raw = String.fromEnvironment(environmentKey);
    if (raw.isEmpty) return null;
    return parse(raw, release: kReleaseMode);
  }

  /// Lança [ArgumentError] para um endereço não aceito.
  static PackageServerConfig parse(
    String raw, {
    required bool release,
    Duration timeout = const Duration(seconds: 15),
    Duration totalTimeout = const Duration(minutes: 2),
    int maxFileBytes = 32 * 1024 * 1024,
    int maxTotalBytes = 64 * 1024 * 1024,
  }) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) {
      throw ArgumentError.value(raw, 'baseUrl', 'endereço inválido');
    }
    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      throw ArgumentError.value(raw, 'baseUrl', 'sem usuário, consulta ou fragmento');
    }
    final https = uri.scheme == 'https';
    final localHttp = uri.scheme == 'http' && !release && _localHosts.contains(uri.host);
    if (!https && !localHttp) {
      throw ArgumentError.value(raw, 'baseUrl', 'use HTTPS (HTTP só local, em desenvolvimento)');
    }
    return PackageServerConfig._(uri, timeout, totalTimeout, maxFileBytes, maxTotalBytes);
  }
}

/// A revisão publicada de uma edição, como o servidor a anuncia. Só serve
/// para decidir se vale baixar: o conteúdo é conferido pelo manifesto.
class PublishedRevisionInfo {
  const PublishedRevisionInfo({
    required this.editionId,
    required this.packageVersion,
    required this.packageHash,
  });

  final String editionId;
  final int packageVersion;
  final String packageHash;
}

/// Falha da consulta. [unavailable]: servidor fora do ar, sem rede ou
/// tempo esgotado (situação normal offline); senão, resposta recusada.
class PackageServerException implements Exception {
  const PackageServerException(this.message, {this.unavailable = false});

  final String message;
  final bool unavailable;

  @override
  String toString() => 'PackageServerException: $message';
}

final RegExp _hash = RegExp(r'^[0-9a-f]{64}$');
final RegExp _planPath = RegExp(r'^assets/map/[A-Za-z0-9][A-Za-z0-9._-]{0,99}\.png$');

/// Caminho aceito dentro de um pacote: o manifesto, os 6 CSVs e a planta
/// em `assets/map/`. Nada mais (nem `..`, nem caminho absoluto).
bool isPackagePath(String path) =>
    path == kManifestPath || kPackageCsvPaths.contains(path) || _planPath.hasMatch(path);

/// Cliente da consulta pública do pacote publicado (Fase 7 do backend):
///
/// - `GET /api/v1/edicoes/{editionId}/publicada`
/// - `GET /api/v1/pacotes/{packageHash}/{caminho}`
///
/// As URLs são sempre montadas aqui, a partir do endereço configurado: as
/// que o servidor devolve no índice são ignoradas. Redirecionamentos são
/// recusados (nenhuma outra origem é seguida), cada etapa tem prazo e cada
/// arquivo é lido com limite de tamanho e conferido por tamanho e SHA-256.
class PackageServerClient {
  PackageServerClient(this.config, {HttpClient Function()? httpClient})
      : _newClient = httpClient ?? HttpClient.new;

  final PackageServerConfig config;
  final HttpClient Function() _newClient;

  Uri _uri(List<String> segments) => config.baseUrl.replace(
        pathSegments: [
          ...config.baseUrl.pathSegments.where((s) => s.isNotEmpty),
          'api', 'v1', ...segments,
        ],
      );

  /// A revisão publicada de [editionId], ou `null` se não houver nenhuma.
  Future<PublishedRevisionInfo?> fetchPublished(String editionId) async {
    final body = await _get(
      _uri(['edicoes', editionId, 'publicada']),
      maxBytes: 256 * 1024,
      allowNotFound: true,
    );
    if (body == null) return null;
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(body));
    } on FormatException {
      throw const PackageServerException('índice ilegível');
    }
    if (json is! Map) throw const PackageServerException('índice ilegível');
    final edition = json['editionId'];
    final version = json['packageVersion'];
    final hash = json['packageHash'];
    if (edition != editionId || version is! int || version < 1 ||
        hash is! String || !_hash.hasMatch(hash)) {
      throw const PackageServerException('índice com dados inválidos');
    }
    return PublishedRevisionInfo(
      editionId: editionId, packageVersion: version, packageHash: hash);
  }

  /// O manifesto do pacote [packageHash]: o único arquivo sem tamanho
  /// conhecido de antemão, lido com limite de 1 MiB e conferido pelo
  /// próprio hash (o `packageHash` é o SHA-256 do manifesto).
  Future<Uint8List> fetchManifest(String packageHash) async {
    if (!_hash.hasMatch(packageHash)) {
      throw const PackageServerException('packageHash inválido');
    }
    final body = await _get(
      _uri(['pacotes', packageHash, ...kManifestPath.split('/')]),
      maxBytes: 1024 * 1024,
    );
    if (sha256.convert(body!).toString() != packageHash) {
      throw const PackageServerException('manifesto: SHA-256 divergente do packageHash');
    }
    return body;
  }

  /// O arquivo [path] do pacote [packageHash], conferido contra
  /// [expectedBytes] e [expectedSha256].
  Future<Uint8List> fetchFile(
    String packageHash,
    String path, {
    required int expectedBytes,
    required String expectedSha256,
  }) async {
    if (!_hash.hasMatch(packageHash) || !isPackagePath(path)) {
      throw PackageServerException('caminho fora do contrato do pacote: $path');
    }
    if (expectedBytes < 0 || expectedBytes > config.maxFileBytes) {
      throw PackageServerException('$path: tamanho acima do limite');
    }
    final body = await _get(
      _uri(['pacotes', packageHash, ...path.split('/')]),
      maxBytes: expectedBytes,
    );
    if (body!.length != expectedBytes) {
      throw PackageServerException('$path: tamanho divergente');
    }
    if (sha256.convert(body).toString() != expectedSha256) {
      throw PackageServerException('$path: SHA-256 divergente');
    }
    return body;
  }

  Future<Uint8List?> _get(Uri uri, {required int maxBytes, bool allowNotFound = false}) async {
    final client = _newClient()
      ..connectionTimeout = config.timeout
      ..autoUncompress = true;
    try {
      return await _send(client, uri, maxBytes: maxBytes, allowNotFound: allowNotFound)
          .timeout(config.totalTimeout);
    } on PackageServerException {
      rethrow;
    } on TimeoutException {
      throw const PackageServerException('tempo esgotado', unavailable: true);
    } on SocketException catch (e) {
      throw PackageServerException('sem conexão (${e.message})', unavailable: true);
    } on HandshakeException {
      throw const PackageServerException('falha na conexão segura', unavailable: true);
    } on HttpException catch (e) {
      throw PackageServerException('conexão interrompida (${e.message})', unavailable: true);
    } finally {
      // Encerra a conexão à força: o corpo de uma resposta recusada nunca é
      // lido (nada de `drain`, que esperaria um servidor sem fim).
      client.close(force: true);
    }
  }

  Future<Uint8List?> _send(
    HttpClient client,
    Uri uri, {
    required int maxBytes,
    required bool allowNotFound,
  }) async {
    final request = await client.getUrl(uri).timeout(config.timeout);
    request.followRedirects = false;
    final response = await request.close().timeout(config.timeout);
    if (response.isRedirect || (response.statusCode >= 300 && response.statusCode < 400)) {
      throw const PackageServerException('redirecionamento recusado');
    }
    if (response.statusCode == HttpStatus.notFound && allowNotFound) return null;
    if (response.statusCode != HttpStatus.ok) {
      throw PackageServerException(
        'resposta ${response.statusCode}',
        unavailable: response.statusCode >= 500,
      );
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(config.timeout)) {
      if (out.length + chunk.length > maxBytes) {
        throw const PackageServerException('resposta maior que o esperado');
      }
      out.add(chunk);
    }
    return out.takeBytes();
  }
}
