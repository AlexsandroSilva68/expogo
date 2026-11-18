import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../sync/package_server_client.dart' show PackageServerConfig;

/// Falha de uma chamada à API do backend (`/api/v1`).
///
/// [unavailable]: sem rede, servidor fora do ar ou tempo esgotado — a
/// situação normal offline, que nunca impede o uso local do app.
/// [status] e [code]: a resposta de erro do backend (`{"error": {"code",
/// "message"}}`), quando houve resposta.
class ApiException implements Exception {
  const ApiException(this.message, {this.status, this.code, this.unavailable = false});

  final String message;
  final int? status;
  final String? code;
  final bool unavailable;

  bool get unauthorized => status == 401;

  @override
  String toString() => 'ApiException($status ${code ?? ''}: $message)';
}

/// Cliente JSON da API do backend, sobre o mesmo endereço e as mesmas
/// regras do cliente de pacotes ([PackageServerConfig]): HTTPS em release,
/// nenhum redirecionamento seguido, prazo por etapa e total, e limite de
/// tamanho das respostas.
///
/// O token de sessão vai só no cabeçalho `Authorization` e nunca aparece em
/// mensagens de erro nem em logs.
class ApiClient {
  ApiClient(this.config, {HttpClient Function()? httpClient})
      : _newClient = httpClient ?? HttpClient.new;

  final PackageServerConfig config;
  final HttpClient Function() _newClient;

  static const int defaultMaxBytes = 2 * 1024 * 1024;

  Uri uri(List<String> segments, [Map<String, String>? query]) {
    final base = config.baseUrl.replace(
      pathSegments: [
        ...config.baseUrl.pathSegments.where((s) => s.isNotEmpty),
        'api', 'v1', ...segments,
      ],
    );
    return query == null || query.isEmpty ? base : base.replace(queryParameters: query);
  }

  Future<Object?> getJson(List<String> segments,
          {Map<String, String>? query, String? token, int maxBytes = defaultMaxBytes}) =>
      _json('GET', uri(segments, query), token: token, maxBytes: maxBytes);

  Future<Object?> postJson(List<String> segments, Object? body,
          {String? token, int maxBytes = defaultMaxBytes}) =>
      _json('POST', uri(segments), body: body, token: token, maxBytes: maxBytes);

  Future<Object?> deleteJson(List<String> segments, {String? token}) =>
      _json('DELETE', uri(segments), token: token, maxBytes: 64 * 1024);

  /// Formulário `multipart/form-data` (ex.: publicação com fotos do
  /// vendedor). [files]: campo, nome do arquivo, tipo e bytes.
  Future<Object?> postMultipart(List<String> segments,
      {required Map<String, String> fields,
      Map<String, List<String>> repeated = const {},
      List<MultipartFile> files = const [],
      String? token}) {
    final boundary = 'expogo-${DateTime.now().microsecondsSinceEpoch}';
    final out = BytesBuilder(copy: false);
    void text(String value) => out.add(utf8.encode(value));
    const crlf = '\r\n';
    for (final e in fields.entries) {
      text('--$boundary${crlf}Content-Disposition: form-data; name="${e.key}"$crlf$crlf');
      text('${e.value}$crlf');
    }
    // Campos com vários valores (ex.: as fotos a retirar).
    for (final e in repeated.entries) {
      for (final v in e.value) {
        text('--$boundary${crlf}Content-Disposition: form-data; name="${e.key}"$crlf$crlf');
        text('$v$crlf');
      }
    }
    for (final f in files) {
      text('--$boundary${crlf}Content-Disposition: form-data; name="${f.field}"; '
          'filename="${f.filename}"${crlf}Content-Type: ${f.contentType}$crlf$crlf');
      out.add(f.bytes);
      text(crlf);
    }
    text('--$boundary--$crlf');
    return _json('POST', uri(segments),
        body: _RawBody(out.takeBytes(), 'multipart/form-data; boundary=$boundary'),
        token: token, maxBytes: defaultMaxBytes);
  }

  /// Bytes de um recurso (ex.: imagem do feed), com limite de tamanho.
  Future<Uint8List> getBytes(List<String> segments,
      {String? token, int maxBytes = 6 * 1024 * 1024}) async {
    final r = await _send('GET', uri(segments), token: token, maxBytes: maxBytes);
    if (r.status != HttpStatus.ok) throw _error(r);
    return r.body;
  }

  Future<Object?> _json(String method, Uri target,
      {Object? body, String? token, required int maxBytes}) async {
    final r = await _send(method, target, body: body, token: token, maxBytes: maxBytes);
    if (r.status == HttpStatus.noContent) return null;
    if (r.status < 200 || r.status >= 300) throw _error(r);
    if (r.body.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(r.body));
    } on FormatException {
      throw const ApiException('resposta ilegível do servidor');
    }
  }

  ApiException _error(_Response r) {
    String? code;
    String message = 'resposta ${r.status}';
    try {
      final json = jsonDecode(utf8.decode(r.body));
      final error = json is Map ? json['error'] : null;
      if (error is Map) {
        code = error['code'] is String ? error['code'] as String : null;
        if (error['message'] is String) message = error['message'] as String;
      }
    } on Object {
      // Corpo não JSON: fica a mensagem genérica.
    }
    return ApiException(message, status: r.status, code: code, unavailable: r.status >= 500);
  }

  Future<_Response> _send(String method, Uri target,
      {Object? body, String? token, required int maxBytes}) async {
    final client = _newClient()
      ..connectionTimeout = config.timeout
      ..autoUncompress = true;
    try {
      return await _exchange(client, method, target, body, token, maxBytes)
          .timeout(config.totalTimeout);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException('tempo esgotado', unavailable: true);
    } on SocketException {
      throw const ApiException('sem conexão com o servidor', unavailable: true);
    } on HandshakeException {
      throw const ApiException('falha na conexão segura', unavailable: true);
    } on HttpException {
      throw const ApiException('conexão interrompida', unavailable: true);
    } finally {
      client.close(force: true);
    }
  }

  Future<_Response> _exchange(HttpClient client, String method, Uri target, Object? body,
      String? token, int maxBytes) async {
    final request = await client.openUrl(method, target).timeout(config.timeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (token != null) request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    if (body is _RawBody) {
      request.headers.set(HttpHeaders.contentTypeHeader, body.contentType);
      request.contentLength = body.bytes.length;
      request.add(body.bytes);
    } else if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      request.headers.contentType = ContentType.json;
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close().timeout(config.timeout);
    if (response.isRedirect || (response.statusCode >= 300 && response.statusCode < 400)) {
      throw const ApiException('redirecionamento recusado');
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(config.timeout)) {
      if (out.length + chunk.length > maxBytes) {
        throw const ApiException('resposta maior que o esperado');
      }
      out.add(chunk);
    }
    return _Response(response.statusCode, out.takeBytes());
  }
}

/// Um arquivo de [ApiClient.postMultipart].
class MultipartFile {
  const MultipartFile(this.field, this.filename, this.contentType, this.bytes);

  final String field;
  final String filename;
  final String contentType;
  final Uint8List bytes;
}

class _RawBody {
  const _RawBody(this.bytes, this.contentType);

  final Uint8List bytes;
  final String contentType;
}

class _Response {
  const _Response(this.status, this.body);

  final int status;
  final Uint8List body;
}
