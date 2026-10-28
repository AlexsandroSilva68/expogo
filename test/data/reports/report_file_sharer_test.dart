import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:io';
import 'dart:typed_data';

import 'package:expogo/data/reports/fair_report_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

/// Isolamento dos arquivos temporários do Excel (correção pós-auditoria):
/// cada exportação grava numa pasta só dela, e nenhuma apaga o arquivo de
/// outra — nem quando têm o mesmo nome público e estão pendentes ao mesmo
/// tempo. O compartilhamento é falso e só termina quando o teste manda.
void main() {
  late Directory tmp;
  late Directory base;
  late _FakeShare share;
  late PlatformReportFileSharer sharer;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('expogo_sharer_');
    base = Directory(p.join(tmp.path, 'relatorios'));
    share = _FakeShare();
    sharer = PlatformReportFileSharer(
      tempDirectory: () async => tmp,
      shareFiles: share.call,
    );
  });
  tearDown(() async {
    await share.close();
    await tmp.delete(recursive: true);
  });

  Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));
  const nome = 'ExpoGo_ABCasa_2026_20261028_1405.xlsx';

  List<String> pastasDeExportacao() => base.existsSync()
      ? (base
            .listSync()
            .whereType<Directory>()
            .map((d) => p.basename(d.path))
            .where((n) => n.startsWith(PlatformReportFileSharer.exportDirPrefix))
            .toList())
      : const [];

  test('duas exportações em sequência: cada uma compartilha o próprio '
      'conteúdo e limpa só a própria pasta', () async {
    final primeira = sharer.share(bytes('primeira'), nome);
    final a = await share.next();
    expect(a.contentAtShare, 'primeira');
    a.complete(ShareResultStatus.success);
    expect(await primeira, ReportShareStatus.shared);
    expect(File(a.path).existsSync(), isFalse);

    final segunda = sharer.share(bytes('segunda'), nome);
    final b = await share.next();
    expect(b.contentAtShare, 'segunda');
    expect(p.basename(b.path), nome);
    b.complete(ShareResultStatus.success);
    await segunda;
    expect(pastasDeExportacao(), isEmpty);
    // A pasta comum continua existindo: nunca é apagada inteira.
    expect(base.existsSync(), isTrue);
  });

  test('duas exportações pendentes com o mesmo nome: caminhos distintos, '
      'conteúdos próprios, e terminar uma não apaga a outra', () async {
    final fa = sharer.share(bytes('conteúdo A'), nome);
    final a = await share.next();
    final fb = sharer.share(bytes('conteúdo B'), nome);
    final b = await share.next();

    // Mesmo nome público, pastas diferentes.
    expect(p.basename(a.path), nome);
    expect(p.basename(b.path), nome);
    expect(p.dirname(a.path), isNot(p.dirname(b.path)));
    expect(pastasDeExportacao(), hasLength(2));

    // Cada arquivo tem o conteúdo da própria operação, inclusive agora,
    // com as duas gravadas.
    expect(File(a.path).readAsStringSync(), 'conteúdo A');
    expect(File(b.path).readAsStringSync(), 'conteúdo B');

    // B termina primeiro (cancelada): só a pasta de B some.
    b.complete(ShareResultStatus.dismissed);
    expect(await fb, ReportShareStatus.dismissed);
    expect(File(b.path).existsSync(), isFalse);
    expect(File(a.path).readAsStringSync(), 'conteúdo A');

    a.complete(ShareResultStatus.success);
    expect(await fa, ReportShareStatus.shared);
    expect(File(a.path).existsSync(), isFalse);
    expect(pastasDeExportacao(), isEmpty);
  });

  test('falha no compartilhamento: erro com a etapa, a própria pasta some e '
      'a de outra exportação pendente fica intacta', () async {
    final fa = sharer.share(bytes('conteúdo A'), nome);
    final a = await share.next();

    final fb = sharer.share(bytes('conteúdo B'), nome);
    final b = await share.next();
    b.fail(StateError('menu indisponível'));
    await expectLater(
      fb,
      throwsA(
        isA<ReportExportException>().having(
          (e) => e.step,
          'step',
          ReportExportStep.share,
        ),
      ),
    );
    expect(File(b.path).existsSync(), isFalse);
    expect(File(a.path).readAsStringSync(), 'conteúdo A');

    a.complete(ShareResultStatus.unavailable);
    expect(await fa, ReportShareStatus.unknown);
  });

  test('falha ao gravar o arquivo: erro "save", nada compartilhado e a '
      'pasta da exportação apagada', () async {
    // Um nome que aponta para uma subpasta inexistente faz a gravação falhar
    // depois de a pasta exclusiva ter sido criada.
    await expectLater(
      sharer.share(bytes('x'), p.join('nao_existe', nome)),
      throwsA(
        isA<ReportExportException>().having(
          (e) => e.step,
          'step',
          ReportExportStep.save,
        ),
      ),
    );
    expect(share.received, 0);
    expect(pastasDeExportacao(), isEmpty);
  });

  test('pasta temporária inutilizável: erro "save" e nada compartilhado', () async {
    // `relatorios` existe como arquivo: a pasta não pode ser criada.
    File(p.join(tmp.path, 'relatorios')).writeAsStringSync('ocupado');
    await expectLater(
      sharer.share(bytes('x'), nome),
      throwsA(
        isA<ReportExportException>().having(
          (e) => e.step,
          'step',
          ReportExportStep.save,
        ),
      ),
    );
    expect(share.received, 0);
  });

  test('sobras antigas são limpas; pastas recentes (em uso) e arquivos '
      'recentes não', () async {
    base.createSync(recursive: true);
    final antigo = DateTime.now().subtract(const Duration(days: 2));
    final velha = Directory(p.join(base.path, 'exportacao_velha'))
      ..createSync();
    File(p.join(velha.path, nome))
      ..writeAsStringSync('velho')
      ..setLastModifiedSync(antigo);
    final solto = File(p.join(base.path, 'ExpoGo_antigo.xlsx'))
      ..writeAsStringSync('versão anterior')
      ..setLastModifiedSync(antigo);
    final emUso = Directory(p.join(base.path, 'exportacao_em_uso'))
      ..createSync();
    File(p.join(emUso.path, nome)).writeAsStringSync('em uso');

    final f = sharer.share(bytes('nova'), nome);
    final call = await share.next();
    expect(velha.existsSync(), isFalse);
    expect(solto.existsSync(), isFalse);
    expect(File(p.join(emUso.path, nome)).readAsStringSync(), 'em uso');
    call.complete(ShareResultStatus.success);
    await f;
  });

  group('ReportExportGate', () {
    test('uma por vez; a trava liga antes de qualquer espera e solta no '
        'fim, mesmo com erro', () async {
      final gate = ReportExportGate();
      var avisos = 0;
      gate.addListener(() => avisos++);
      final pendente = Completer<int>();

      final primeira = gate.tryRun(() => pendente.future);
      expect(primeira, isNotNull);
      expect(gate.isBusy, isTrue);
      // Mesmo quadro, sem nenhuma espera: a segunda é recusada.
      expect(gate.tryRun(() async => 2), isNull);

      pendente.completeError(StateError('falhou'));
      await expectLater(primeira, throwsStateError);
      expect(gate.isBusy, isFalse);
      expect(avisos, 2);

      expect(await gate.tryRun(() async => 3), 3);
      expect(gate.isBusy, isFalse);
    });

    test('erro síncrono da tarefa também solta a trava', () async {
      final gate = ReportExportGate();
      await expectLater(
        gate.tryRun<int>(() => throw StateError('síncrono')),
        throwsStateError,
      );
      expect(gate.isBusy, isFalse);
    });
  });
}

/// Uma chamada ao compartilhamento falso.
class _Call {
  final String path;

  /// Conteúdo do arquivo no instante em que foi entregue ao compartilhamento.
  final String contentAtShare;
  final Completer<ShareResult> _done = Completer();

  _Call(this.path, this.contentAtShare);

  void complete(ShareResultStatus status) =>
      _done.complete(ShareResult('', status));
  void fail(Object error) => _done.completeError(error);
}

class _FakeShare {
  final _calls = StreamController<_Call>();
  late final StreamIterator<_Call> _it = StreamIterator(_calls.stream);
  int received = 0;

  Future<ShareResult> call(ShareParams params) {
    final path = params.files!.single.path;
    final call = _Call(path, File(path).readAsStringSync());
    received++;
    _calls.add(call);
    return call._done.future;
  }

  /// A próxima chamada recebida (espera por ela, sem temporizador).
  Future<_Call> next() async {
    if (!await _it.moveNext()) throw StateError('sem chamadas');
    return _it.current;
  }

  /// Encerra sem esperar ouvinte: o `done` de um stream nunca escutado não
  /// completa.
  Future<void> close() async {
    await _it.cancel();
    unawaited(_calls.close());
  }
}
