import 'dart:io';
import 'dart:typed_data';

/// Magic do cabeçalho do rollback journal do SQLite (`aJournalMagic`).
const List<int> sqliteJournalMagic = [
  0xd9, 0xd5, 0x05, 0xf9, 0x20, 0xa1, 0x63, 0xd7, //
];

/// Tamanho do cabeçalho do rollback journal (magic, nRec, nonce, tamanho
/// original do banco, setor e página).
const int sqliteJournalHeaderBytes = 28;

/// Estado do `-journal` ao lado de um banco, pela leitura dos bytes.
enum JournalState {
  /// Não existe.
  ausente,

  /// Existe com 0 bytes (modo `TRUNCATE`).
  vazio,

  /// Magic zerado (os 8 primeiros bytes). O SQLite só considera "quente" um
  /// journal cujo primeiro byte não é zero, e só escreve no banco depois de
  /// gravar o magic (sincronização do journal antes da primeira página no
  /// banco). Cobre o journal do modo `PERSIST` depois do commit (cabeçalho
  /// todo zerado) **e** o de uma transação interrompida antes de escrever no
  /// banco (magic zerado, resto do cabeçalho preenchido).
  residual,

  /// Magic exato do SQLite: uma transação pode ter sido interrompida durante
  /// a escrita no banco. Exige a recuperação do próprio SQLite antes de
  /// qualquer leitura, backup ou migração.
  ativo,

  /// Qualquer outro conteúdo (magic desconhecido, arquivo curto com bytes não
  /// zero) ou entrada que não é arquivo regular. Não é reconhecido: nada é
  /// feito com o banco.
  invalido,
}

/// Leitura do `-journal` (só leitura; nunca altera o arquivo).
class JournalInspection {
  final JournalState state;
  final int length;

  /// Até [sqliteJournalHeaderBytes] bytes iniciais (vazio se não leu).
  final Uint8List header;
  final String motivo;

  const JournalInspection(this.state, this.length, this.header, this.motivo);

  /// Sem recuperação pendente pela leitura dos bytes. **Não basta sozinho:**
  /// a confirmação é a leitura do SQLite (ver a recuperação e o backup).
  bool get semPendencia =>
      state == JournalState.ausente ||
      state == JournalState.vazio ||
      state == JournalState.residual;

  @override
  String toString() =>
      'JournalInspection(${state.name}, $length bytes, $motivo, '
      'cabeçalho=${header.toList()})';
}

/// Classifica `<dbPath>-journal` pelas regras do pager do SQLite. Só lê.
Future<JournalInspection> inspectRollbackJournal(String dbPath) async {
  final path = '$dbPath-journal';
  final type = await FileSystemEntity.type(path, followLinks: false);
  if (type == FileSystemEntityType.notFound) {
    return JournalInspection(JournalState.ausente, 0, Uint8List(0), 'ausente');
  }
  if (type != FileSystemEntityType.file) {
    return JournalInspection(
      JournalState.invalido,
      0,
      Uint8List(0),
      '-journal não é arquivo regular ($type)',
    );
  }
  final file = File(path);
  final length = await file.length();
  if (length == 0) {
    return JournalInspection(JournalState.vazio, 0, Uint8List(0), 'vazio');
  }
  final raf = await file.open();
  final Uint8List header;
  try {
    header = await raf.read(sqliteJournalHeaderBytes);
  } finally {
    await raf.close();
  }
  final magicLength = header.length < 8 ? header.length : 8;
  final magic = header.sublist(0, magicLength);
  if (magic.every((b) => b == 0)) {
    return JournalInspection(
      JournalState.residual,
      length,
      header,
      header.every((b) => b == 0)
          ? 'cabeçalho zerado (PERSIST depois do commit/rollback)'
          : 'magic zerado: nada foi escrito no banco por esta transação',
    );
  }
  if (magicLength == 8 &&
      List.generate(8, (i) => magic[i] == sqliteJournalMagic[i]).every((x) => x)) {
    return JournalInspection(
      JournalState.ativo,
      length,
      header,
      'magic presente: transação possivelmente interrompida durante a escrita',
    );
  }
  return JournalInspection(
    JournalState.invalido,
    length,
    header,
    'conteúdo não reconhecido no início do -journal',
  );
}
