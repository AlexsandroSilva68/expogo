import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Estado da preparação registrado no marcador.
enum MarkerState { preparando, pronto }

/// Como o v1 surgiu.
enum MarkerOrigin {
  nova,
  migracao,

  /// v1 válido encontrado sem marcador: o banco é a verdade; só a evidência
  /// se perdeu.
  reconstituido,
}

/// Resultado da última tentativa iniciada.
enum MarkerAttemptResult {
  /// Gravado **antes** de cada tentativa. Encontrado no boot seguinte com o
  /// banco intacto, significa que o processo foi interrompido.
  emAndamento,
  transitoria,
  estrutural,
  incerta,

  /// Só com [MarkerState.pronto].
  concluida,
}

/// O formato do marcador ou um valor dele é inválido.
class InstallationMarkerFormatException implements Exception {
  final String message;
  const InstallationMarkerFormatException(this.message);

  @override
  String toString() => 'InstallationMarkerFormatException: $message';
}

/// Marcador de instalação do banco do visitante (contrato v1, §4).
///
/// **Só evidência**, nunca fonte da verdade: registra que uma preparação
/// começou ou terminou, para que o boot seguinte reconheça a combinação
/// banco × marcador. Não guarda nenhum dado do visitante.
///
/// Formato canônico: JSON UTF-8 com as chaves na ordem de [encode], sem
/// espaços. A decodificação é estrita: chave a mais ou a menos, tipo
/// diferente ou combinação incoerente torna o marcador inválido.
class InstallationMarker {
  static const int formatVersion = 1;

  /// Versão do migrador que escreveu o marcador. Uma falha estrutural só é
  /// repetida automaticamente quando esta versão muda (ver a política).
  static const int currentMigratorVersion = 1;

  /// Tamanho máximo aceito na leitura.
  static const int maxBytes = 4096;

  final MarkerState estado;
  final MarkerOrigin origem;

  /// Hash canônico do S0 (selo do backup), só com [MarkerOrigin.migracao].
  final String? s0;

  /// Tentativas iniciadas nesta preparação.
  final int tentativas;

  /// Interrupções seguidas (tentativas que terminaram sem resultado
  /// registrado). Volta a 0 quando uma tentativa registra resultado.
  final int interrupcoesSeguidas;
  final MarkerAttemptResult ultimoResultado;
  final int migrador;

  /// Instante UTC da gravação, em ISO-8601 (`…Z`).
  final String atualizadoEm;

  InstallationMarker({
    required this.estado,
    required this.origem,
    this.s0,
    required this.tentativas,
    this.interrupcoesSeguidas = 0,
    required this.ultimoResultado,
    this.migrador = currentMigratorVersion,
    required this.atualizadoEm,
  }) {
    final problem = _problem();
    if (problem != null) throw InstallationMarkerFormatException(problem);
  }

  static final RegExp _sha256Hex = RegExp(r'^[0-9a-f]{64}$');

  String? _problem() {
    if ((origem == MarkerOrigin.migracao) != (s0 != null)) {
      return 's0 presente se, e só se, a origem for migracao';
    }
    if (s0 != null && !_sha256Hex.hasMatch(s0!)) return 's0 fora do formato';
    if (tentativas < 0 || interrupcoesSeguidas < 0) {
      return 'contadores negativos';
    }
    if (interrupcoesSeguidas > tentativas) {
      return 'mais interrupções que tentativas';
    }
    if ((estado == MarkerState.pronto) !=
        (ultimoResultado == MarkerAttemptResult.concluida)) {
      return 'resultado "concluida" se, e só se, o estado for pronto';
    }
    if (origem == MarkerOrigin.reconstituido && estado != MarkerState.pronto) {
      return 'reconstituido só existe como pronto';
    }
    if (migrador < 1) return 'versão do migrador inválida';
    final parsed = DateTime.tryParse(atualizadoEm);
    if (parsed == null || !parsed.isUtc || !atualizadoEm.endsWith('Z')) {
      return 'atualizadoEm precisa ser ISO-8601 UTC';
    }
    return null;
  }

  static const List<String> _keys = [
    'formato',
    'estado',
    'origem',
    's0',
    'tentativas',
    'interrupcoesSeguidas',
    'ultimoResultado',
    'migrador',
    'atualizadoEm',
  ];

  Uint8List encode() => Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'formato': formatVersion,
        'estado': estado.name,
        'origem': origem.name,
        's0': s0,
        'tentativas': tentativas,
        'interrupcoesSeguidas': interrupcoesSeguidas,
        'ultimoResultado': ultimoResultado.name,
        'migrador': migrador,
        'atualizadoEm': atualizadoEm,
      }),
    ),
  );

  /// Decodificação estrita. Lança [InstallationMarkerFormatException].
  static InstallationMarker decode(List<int> bytes) {
    if (bytes.length > maxBytes) {
      throw const InstallationMarkerFormatException('arquivo grande demais');
    }
    final Object? root;
    try {
      root = jsonDecode(utf8.decode(bytes));
    } on FormatException catch (e) {
      throw InstallationMarkerFormatException('JSON inválido: ${e.message}');
    }
    if (root is! Map<String, Object?>) {
      throw const InstallationMarkerFormatException('raiz não é objeto');
    }
    final keys = root.keys.toSet();
    if (keys.length != _keys.length || !keys.containsAll(_keys)) {
      throw InstallationMarkerFormatException('chaves ${root.keys.toList()}');
    }
    if (root['formato'] != formatVersion) {
      throw InstallationMarkerFormatException('formato ${root['formato']}');
    }
    T named<T extends Enum>(List<T> values, String key) {
      final v = root as Map<String, Object?>;
      final raw = v[key];
      for (final e in values) {
        if (e.name == raw) return e;
      }
      throw InstallationMarkerFormatException('$key = $raw');
    }

    int integer(String key) {
      final v = (root as Map<String, Object?>)[key];
      if (v is! int) throw InstallationMarkerFormatException('$key = $v');
      return v;
    }

    final s0 = root['s0'];
    final at = root['atualizadoEm'];
    if (s0 != null && s0 is! String) {
      throw const InstallationMarkerFormatException('s0 não é texto');
    }
    if (at is! String) {
      throw const InstallationMarkerFormatException('atualizadoEm não é texto');
    }
    final marker = InstallationMarker(
      estado: named(MarkerState.values, 'estado'),
      origem: named(MarkerOrigin.values, 'origem'),
      s0: s0 as String?,
      tentativas: integer('tentativas'),
      interrupcoesSeguidas: integer('interrupcoesSeguidas'),
      ultimoResultado: named(MarkerAttemptResult.values, 'ultimoResultado'),
      migrador: integer('migrador'),
      atualizadoEm: at,
    );
    // Forma canônica: bytes diferentes do que a codificação produz (espaços,
    // ordem, escapes) não são um marcador deste app.
    if (!_sameBytes(marker.encode(), bytes)) {
      throw const InstallationMarkerFormatException('forma não canônica');
    }
    return marker;
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  String toString() => 'InstallationMarker(${utf8.decode(encode())})';
}

/// Resultado de uma leitura do marcador. Ler nunca altera nada.
sealed class MarkerRead {
  const MarkerRead();
}

class MarkerAbsent extends MarkerRead {
  const MarkerAbsent();
}

class MarkerValid extends MarkerRead {
  final InstallationMarker marker;

  /// Bytes exatamente como lidos (base da troca condicional em [write]).
  final Uint8List bytes;

  const MarkerValid(this.marker, this.bytes);
}

/// Presente, mas inválido (formato, valores ou tipo de arquivo). **Nunca é
/// sobrescrito nem apagado**: é evidência.
class MarkerInvalid extends MarkerRead {
  final String motivo;
  const MarkerInvalid(this.motivo);
}

/// Erro de E/S ao ler: o estado é desconhecido nesta sessão.
class MarkerUnreadable extends MarkerRead {
  final String motivo;
  const MarkerUnreadable(this.motivo);
}

/// Resultado de uma gravação.
sealed class MarkerWriteResult {
  const MarkerWriteResult();
}

class MarkerWritten extends MarkerWriteResult {
  final MarkerValid current;
  const MarkerWritten(this.current);
}

/// O marcador no disco não é o esperado (inclusive inválido): nada foi
/// gravado.
class MarkerConflict extends MarkerWriteResult {
  final String motivo;
  const MarkerConflict(this.motivo);
}

/// A gravação falhou ou a releitura não confirmou o conteúdo.
class MarkerWriteFailed extends MarkerWriteResult {
  final String motivo;
  const MarkerWriteFailed(this.motivo);
}

/// Leitura e gravação do marcador em `<dir>/instalacao.json`.
///
/// ## Gravação
///
/// Troca condicional: só grava se o que está no disco for exatamente o
/// [MarkerRead] esperado (ausente, ou válido com os mesmos bytes). Um
/// marcador inválido nunca é sobrescrito. O conteúdo vai para um arquivo
/// temporário exclusivo na mesma pasta, gravado com `flush`, renomeado por
/// cima do marcador e **relido** para conferir os bytes.
///
/// ## Limites de durabilidade
///
/// - O `rename` é atômico no mesmo sistema de arquivos: o marcador nunca
///   fica pela metade.
/// - O `dart:io` não sincroniza o **diretório** (`fsync`): depois de uma
///   queda de energia, o marcador pode voltar à versão anterior ou sumir.
///   Consequências aceitas: o contador de tentativas pode ficar uma abaixo
///   do real a cada queda; um `pronto` pode voltar a `preparando` (o boot
///   seguinte finaliza de novo) ou desaparecer (vira `reconstituido`).
/// - O marcador nunca decide sozinho: a classificação do banco prevalece.
/// - A troca condicional protege contra estado inesperado **neste**
///   processo; não é exclusão entre processos (a coordenação é única por
///   desenho, na integração).
/// - Temporários de uma gravação interrompida ficam na pasta (nunca são
///   apagados às cegas) e não afetam a leitura.
class InstallationMarkerStore {
  InstallationMarkerStore(this.directory);

  final String directory;

  static const String fileName = 'instalacao.json';

  String get path => p.join(directory, fileName);

  Future<MarkerRead> read() async {
    try {
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.notFound) return const MarkerAbsent();
      if (type != FileSystemEntityType.file) {
        return MarkerInvalid('marcador não é arquivo regular ($type)');
      }
      final file = File(path);
      if (await file.length() > InstallationMarker.maxBytes) {
        return const MarkerInvalid('arquivo grande demais');
      }
      final bytes = await file.readAsBytes();
      try {
        return MarkerValid(InstallationMarker.decode(bytes), bytes);
      } on InstallationMarkerFormatException catch (e) {
        return MarkerInvalid(e.message);
      }
    } on IOException catch (e) {
      return MarkerUnreadable('$e');
    }
  }

  Future<MarkerWriteResult> write(
    InstallationMarker next, {
    required MarkerRead expected,
  }) async {
    if (expected is! MarkerAbsent && expected is! MarkerValid) {
      return const MarkerConflict('só se grava sobre ausente ou válido');
    }
    final current = await read();
    final same = switch ((expected, current)) {
      (MarkerAbsent(), MarkerAbsent()) => true,
      (MarkerValid(bytes: final a), MarkerValid(bytes: final b)) =>
        InstallationMarker._sameBytes(a, b),
      _ => false,
    };
    if (!same) {
      return MarkerConflict('marcador no disco mudou: ${current.runtimeType}');
    }

    final bytes = next.encode();
    File? temp;
    try {
      final dir = Directory(directory);
      final dirType = await FileSystemEntity.type(directory, followLinks: false);
      if (dirType == FileSystemEntityType.notFound) {
        await dir.create(recursive: true);
      } else if (dirType != FileSystemEntityType.directory) {
        return MarkerWriteFailed('$directory não é diretório ($dirType)');
      }
      temp = File(
        p.join(
          directory,
          '$fileName.${DateTime.now().microsecondsSinceEpoch}.tmp',
        ),
      );
      await temp.create(exclusive: true);
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(path);
      temp = null;
    } on IOException catch (e) {
      if (temp != null) {
        try {
          await temp.delete();
        } on IOException {
          // O temporário fica; não é o marcador.
        }
      }
      return MarkerWriteFailed('gravação falhou: $e');
    }

    final reread = await read();
    if (reread is MarkerValid &&
        InstallationMarker._sameBytes(reread.bytes, bytes)) {
      return MarkerWritten(reread);
    }
    return MarkerWriteFailed('releitura não confirmou o conteúdo gravado');
  }
}
