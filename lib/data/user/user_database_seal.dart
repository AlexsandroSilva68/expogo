import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;

import 'sqlite_value_codec.dart';
import 'user_database_gate.dart';
import 'user_database_materializer.dart';
import 'user_database_schema.dart';

/// Selo de integridade de um candidato materializado (F5.3.2B2.2b-4).
///
/// Valor imutável, **só dados**. Vincula, no momento da criação, os bytes
/// físicos do arquivo principal do candidato ao conteúdo lógico (o hash da
/// serialização canônica de S0.app da B2.2b-2) e aos metadados do banco.
///
/// **Limites:**
/// - [verifySeal] confere só a integridade **física** (nome, ausência de
///   auxiliares, tamanho e SHA-256). Não relê nem valida o conteúdo lógico
///   SQLite: a verificação profunda na restauração é da orquestração futura.
/// - O hash de S0 só é vinculado ao arquivo na criação do selo
///   ([sealCandidate]), que exige um candidato verificado pela B2.2b-3.
/// - Não garante consistência temporal entre as capturas independentes da
///   origem.
/// - SHA-256 não é assinatura digital nem autenticação: quem altera o
///   arquivo pode regravar o selo.
/// - O comportamento no Android continua pendente (H8).
///
/// Sem `editionId` na v1: o banco v0 não tem edição, e o identificador é
/// declarado no manifesto do ADR-F53-001 (ainda não implementado).
class UserDatabaseSeal {
  /// Identificador do formato do selo.
  static const String format = 'expogo-user-backup-seal';

  /// Versão do formato do selo.
  static const int version = 1;

  /// Basename do arquivo principal selado (sem diretório).
  final String fileName;
  final int fileBytes;

  /// SHA-256 do arquivo principal, 64 hex minúsculos.
  final String fileSha256;

  /// Tamanho e SHA-256 da serialização canônica de S0.app.
  final int s0AppBytes;
  final String s0AppSha256;

  /// Metadados do banco selado (v1: `v0Completo`, `UTF-8`).
  final String classe;
  final int userVersion;
  final String encoding;

  /// Valida todos os campos; um valor inválido lança
  /// [UserDatabaseSealFormatException]. Só há selos válidos.
  UserDatabaseSeal({
    required this.fileName,
    required this.fileBytes,
    required this.fileSha256,
    required this.s0AppBytes,
    required this.s0AppSha256,
    required this.classe,
    required this.userVersion,
    required this.encoding,
  }) {
    _validate();
  }

  void _validate() {
    if (!_isBasename(fileName)) {
      throw UserDatabaseSealFormatException('arquivo.nome inválido: $fileName');
    }
    for (final (name, n) in [
      ('arquivo.bytes', fileBytes),
      ('s0App.bytes', s0AppBytes),
      ('banco.userVersion', userVersion),
    ]) {
      if (n < 0) throw UserDatabaseSealFormatException('$name negativo: $n');
    }
    for (final (name, h) in [
      ('arquivo.sha256', fileSha256),
      ('s0App.sha256', s0AppSha256),
    ]) {
      if (!_sha256Hex.hasMatch(h)) {
        throw UserDatabaseSealFormatException('$name inválido: $h');
      }
    }
    if (classe != UserDatabaseClass.v0Completo.name) {
      throw UserDatabaseSealFormatException('banco.classe não admitida: $classe');
    }
    if (encoding != 'UTF-8') {
      throw UserDatabaseSealFormatException(
        'banco.encoding não admitido: $encoding',
      );
    }
  }

  static final RegExp _sha256Hex = RegExp(r'^[0-9a-f]{64}$');

  static bool _isBasename(String name) =>
      name.isNotEmpty &&
      name != '.' &&
      name != '..' &&
      !name.contains('/') &&
      !name.contains(r'\') &&
      !name.contains('\u0000');

  @override
  bool operator ==(Object other) =>
      other is UserDatabaseSeal &&
      other.fileName == fileName &&
      other.fileBytes == fileBytes &&
      other.fileSha256 == fileSha256 &&
      other.s0AppBytes == s0AppBytes &&
      other.s0AppSha256 == s0AppSha256 &&
      other.classe == classe &&
      other.userVersion == userVersion &&
      other.encoding == encoding;

  @override
  int get hashCode => Object.hash(
    fileName,
    fileBytes,
    fileSha256,
    s0AppBytes,
    s0AppSha256,
    classe,
    userVersion,
    encoding,
  );

  @override
  String toString() => 'UserDatabaseSeal(${utf8.decode(encodeSeal(this))})';
}

/// Bytes de selo malformados, ou campos inválidos.
class UserDatabaseSealFormatException implements Exception {
  final String message;
  final Object? cause;

  const UserDatabaseSealFormatException(this.message, [this.cause]);

  @override
  String toString() =>
      'UserDatabaseSealFormatException: $message'
      '${cause == null ? '' : ' ($cause)'}';
}

/// Abre um arquivo para leitura em stream — injetável para testes de falha.
typedef OpenFileRead = Stream<List<int>> Function(String path);

Stream<List<int>> _defaultOpenRead(String path) => File(path).openRead();

const List<String> _auxSuffixes = ['-wal', '-journal', '-shm'];

final int _s0AppVersion = int.parse(s0AppCanonicalVersion);

// ==========================================================================
// Formato
// ==========================================================================

/// JSON UTF-8 compacto, com ordem fixa de chaves: o mesmo selo gera sempre
/// os mesmos bytes.
Uint8List encodeSeal(UserDatabaseSeal seal) {
  final json = <String, Object>{
    'formato': UserDatabaseSeal.format,
    'versao': UserDatabaseSeal.version,
    'arquivo': <String, Object>{
      'nome': seal.fileName,
      'bytes': seal.fileBytes,
      'sha256': seal.fileSha256,
    },
    's0App': <String, Object>{
      'formato': s0AppCanonicalFormat,
      'versao': _s0AppVersion,
      'bytes': seal.s0AppBytes,
      'sha256': seal.s0AppSha256,
    },
    'banco': <String, Object>{
      'classe': seal.classe,
      'userVersion': seal.userVersion,
      'encoding': seal.encoding,
    },
  };
  return Uint8List.fromList(utf8.encode(jsonEncode(json)));
}

/// Decodificação estrita: UTF-8 válido, JSON objeto, exatamente os campos
/// da v1 com os tipos certos, formato e versões conhecidos e, por fim, os
/// bytes idênticos à forma canônica (sem espaços, chaves fora de ordem ou
/// repetidas). Qualquer desvio lança [UserDatabaseSealFormatException].
UserDatabaseSeal decodeSeal(List<int> bytes) {
  final Object? root;
  try {
    root = jsonDecode(utf8.decode(bytes));
  } on FormatException catch (e) {
    throw UserDatabaseSealFormatException('JSON ou UTF-8 inválido', e);
  }
  final top = _object(root, 'selo', const [
    'formato',
    'versao',
    'arquivo',
    's0App',
    'banco',
  ]);
  if (top['formato'] != UserDatabaseSeal.format) {
    throw UserDatabaseSealFormatException(
      'formato desconhecido: ${top['formato']}',
    );
  }
  if (_int(top['versao'], 'versao') != UserDatabaseSeal.version) {
    throw UserDatabaseSealFormatException(
      'versão desconhecida: ${top['versao']}',
    );
  }
  final file = _object(top['arquivo'], 'arquivo', const [
    'nome',
    'bytes',
    'sha256',
  ]);
  final s0 = _object(top['s0App'], 's0App', const [
    'formato',
    'versao',
    'bytes',
    'sha256',
  ]);
  if (s0['formato'] != s0AppCanonicalFormat ||
      _int(s0['versao'], 's0App.versao') != _s0AppVersion) {
    throw UserDatabaseSealFormatException(
      's0App com formato ou versão desconhecidos: '
      '${s0['formato']} ${s0['versao']}',
    );
  }
  final db = _object(top['banco'], 'banco', const [
    'classe',
    'userVersion',
    'encoding',
  ]);
  final seal = UserDatabaseSeal(
    fileName: _string(file['nome'], 'arquivo.nome'),
    fileBytes: _int(file['bytes'], 'arquivo.bytes'),
    fileSha256: _string(file['sha256'], 'arquivo.sha256'),
    s0AppBytes: _int(s0['bytes'], 's0App.bytes'),
    s0AppSha256: _string(s0['sha256'], 's0App.sha256'),
    classe: _string(db['classe'], 'banco.classe'),
    userVersion: _int(db['userVersion'], 'banco.userVersion'),
    encoding: _string(db['encoding'], 'banco.encoding'),
  );
  if (!_sameBytes(encodeSeal(seal), bytes)) {
    throw const UserDatabaseSealFormatException('bytes fora da forma canônica');
  }
  return seal;
}

Map<String, Object?> _object(Object? v, String name, List<String> keys) {
  if (v is! Map<String, Object?>) {
    throw UserDatabaseSealFormatException('$name não é um objeto');
  }
  final missing = keys.where((k) => !v.containsKey(k)).toList();
  final extra = v.keys.where((k) => !keys.contains(k)).toList();
  if (missing.isNotEmpty || extra.isNotEmpty) {
    throw UserDatabaseSealFormatException(
      '$name com campos faltantes $missing ou extras $extra',
    );
  }
  return v;
}

int _int(Object? v, String name) {
  if (v is! int) throw UserDatabaseSealFormatException('$name não é inteiro');
  return v;
}

String _string(Object? v, String name) {
  if (v is! String) throw UserDatabaseSealFormatException('$name não é texto');
  return v;
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// ==========================================================================
// Criação
// ==========================================================================

/// Sela um candidato **aprovado** pela B2.2b-3 ([MaterializedCandidate] só
/// existe dentro de um `StepSucceeded`). Não abre conexões SQLite e não
/// cria nem escreve arquivos: só lê.
///
/// 1. nenhum `-wal`, `-journal` ou `-shm` ao lado do destino e da cópia;
/// 2. tamanho e SHA-256 do destino, por stream, com a quantidade lida igual
///    ao tamanho físico (leitura curta é recusada);
/// 3. tamanho e SHA-256 da cópia isolada verificada — precisam ser iguais
///    aos do destino (os bytes selados são os que foram verificados);
/// 4. canônico de S0.app **recalculado** a partir de [src] e comparado com
///    o buffer do candidato, que nunca é usado como fonte;
/// 5. selo construído e conferido por `decodeSeal(encodeSeal(s)) == s`.
///
/// [StepRefused] para divergência ou metadados incompatíveis;
/// [StepRetryable] para erro de E/S ([IOException]).
Future<StepResult<UserDatabaseSeal>> sealCandidate(
  MaterializationSource src,
  MaterializedCandidate candidate, {
  OpenFileRead openRead = _defaultOpenRead,
}) async {
  try {
    final classe = src.capture.classe;
    if (classe != UserDatabaseClass.v0Completo) {
      return StepRefused('classe ${classe.name} não é v0Completo');
    }
    final encoding = src.textBytes.encoding;
    if (encoding != 'UTF-8') {
      return StepRefused('codificação $encoding não admitida');
    }

    for (final path in [candidate.path, candidate.verificationCopyPath]) {
      final problem = await _physicalProblem(path);
      if (problem != null) return StepRefused(problem);
    }

    // Leitura curta nunca é selada: o lido precisa cobrir o arquivo inteiro,
    // mesmo que destino e cópia produzam os mesmos bytes parciais.
    final hashed = <(int, String)>[];
    for (final path in [candidate.path, candidate.verificationCopyPath]) {
      final physical = await File(path).length();
      final read = await _hashFile(path, openRead);
      if (read.$1 != physical) {
        return StepRefused(
          'leitura parcial de $path: ${read.$1} de $physical bytes',
        );
      }
      hashed.add(read);
    }
    final [target, copy] = hashed;
    if (target.$1 != copy.$1 || target.$2 != copy.$2) {
      return StepRefused(
        'destino (${target.$1} bytes, ${target.$2}) diferente da cópia '
        'verificada (${copy.$1} bytes, ${copy.$2})',
      );
    }

    final Uint8List canonical;
    try {
      canonical = encodeS0AppCanonical(src.capture.snapshot.app);
    } on S0CanonicalEncodingException catch (e) {
      return StepRefused('S0 não serializável: $e');
    }
    if (!_sameBytes(canonical, candidate.s0AppCanonical)) {
      return const StepRefused(
        'buffer canônico do candidato diverge do S0 recalculado',
      );
    }

    final UserDatabaseSeal seal;
    try {
      seal = UserDatabaseSeal(
        fileName: p.basename(candidate.path),
        fileBytes: target.$1,
        fileSha256: target.$2,
        s0AppBytes: canonical.length,
        s0AppSha256: sha256.convert(canonical).toString(),
        classe: classe.name,
        userVersion: src.capture.snapshot.app.userVersion,
        encoding: encoding,
      );
    } on UserDatabaseSealFormatException catch (e) {
      return StepRefused('metadados incompatíveis com o selo: $e');
    }
    try {
      if (decodeSeal(encodeSeal(seal)) != seal) {
        return const StepRefused('selo não sobrevive à ida e volta');
      }
    } on UserDatabaseSealFormatException catch (e) {
      return StepRefused('selo não sobrevive à ida e volta: $e');
    }
    return StepSucceeded(seal);
  } on IOException catch (e) {
    return StepRetryable('E/S falhou ao selar: $e');
  }
}

// ==========================================================================
// Verificação
// ==========================================================================

/// Confere a integridade **física** de [path] contra [seal]: campos e versão
/// válidos, basename igual, arquivo regular presente, nenhum auxiliar,
/// tamanho e SHA-256 (por stream). **Não** relê o conteúdo lógico SQLite.
///
/// [StepSucceeded] = integridade física confirmada; [StepRefused] = ausência
/// ou divergência definitiva; [StepRetryable] = erro de E/S recuperável.
Future<StepResult<void>> verifySeal(
  UserDatabaseSeal seal,
  String path, {
  OpenFileRead openRead = _defaultOpenRead,
}) async {
  try {
    seal._validate();
  } on UserDatabaseSealFormatException catch (e) {
    return StepRefused('selo inválido: $e');
  }
  if (p.basename(path) != seal.fileName) {
    return StepRefused(
      'nome ${p.basename(path)} diferente do selado (${seal.fileName})',
    );
  }
  try {
    final problem = await _physicalProblem(path);
    if (problem != null) return StepRefused(problem);

    final length = await File(path).length();
    if (length != seal.fileBytes) {
      return StepRefused(
        'tamanho $length diferente do selado (${seal.fileBytes})',
      );
    }
    final (hashedLength, digest) = await _hashFile(path, openRead);
    if (hashedLength != seal.fileBytes) {
      return StepRefused(
        'tamanho lido $hashedLength diferente do selado (${seal.fileBytes})',
      );
    }
    if (digest != seal.fileSha256) {
      return StepRefused('SHA-256 $digest diferente do selado');
    }
    return const StepSucceeded<void>(null);
  } on IOException catch (e) {
    return StepRetryable('E/S falhou ao verificar o selo: $e');
  }
}

// ==========================================================================
// Auxiliares de arquivo (só leitura)
// ==========================================================================

/// Motivo de recusa física de [path], ou `null`: ausente, não regular
/// (diretório ou link) ou com auxiliar SQLite ao lado.
Future<String?> _physicalProblem(String path) async {
  final type = await FileSystemEntity.type(path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return 'arquivo ausente: $path';
  if (type != FileSystemEntityType.file) {
    return 'não é arquivo regular ($type): $path';
  }
  for (final suffix in _auxSuffixes) {
    if (await FileSystemEntity.type('$path$suffix', followLinks: false) !=
        FileSystemEntityType.notFound) {
      return 'auxiliar presente: $path$suffix';
    }
  }
  return null;
}

/// Tamanho efetivamente lido e SHA-256 (hex minúsculo), por stream.
Future<(int, String)> _hashFile(String path, OpenFileRead openRead) async {
  var length = 0;
  final digest = await sha256
      .bind(
        openRead(path).map((chunk) {
          length += chunk.length;
          return chunk;
        }),
      )
      .single;
  return (length, digest.toString());
}
