import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:io';
import 'dart:typed_data';

import 'package:expogo/data/reports/fair_report_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

/// Arquivos do relatório Excel (F5.5): cada exportação grava numa pasta só
/// dela; abrir e compartilhar usam o **mesmo** arquivo, sem gerar outro; e
/// o arquivo só é apagado quando nenhum aplicativo externo pode estar
/// lendo. O compartilhamento e a abertura são falsos e só terminam quando o
/// teste manda.
void main() {
  late Directory tmp;
  late Directory base;
  late _FakeShare share;
  late _FakeOpen open;
  late PlatformReportFileHandler files;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('expogo_files_');
    base = Directory(p.join(tmp.path, 'relatorios'));
    share = _FakeShare();
    open = _FakeOpen();
    files = PlatformReportFileHandler(
      tempDirectory: () async => tmp,
      shareFiles: share.call,
      openFile: open.call,
    );
  });
  tearDown(() async {
    await share.close();
    await open.close();
    await tmp.delete(recursive: true);
  });

  Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));
  const nome = 'ExpoGo_ABCasa_2026_20261028_1405.xlsx';

  List<String> pastasDeExportacao() => base.existsSync()
      ? (base
            .listSync()
            .whereType<Directory>()
            .map((d) => p.basename(d.path))
            .where(
              (n) => n.startsWith(PlatformReportFileHandler.exportDirPrefix),
            )
            .toList())
      : const [];

  Matcher falhaNa(ReportExportStep step) => throwsA(
    isA<ReportExportException>().having((e) => e.step, 'step', step),
  );

  group('gravação e isolamento', () {
    test('duas exportações com o mesmo nome: caminhos distintos, conteúdos '
        'próprios, e o arquivo continua lá depois de gravado', () async {
      final a = await files.save(bytes('conteúdo A'), nome, kXlsxMimeType);
      final b = await files.save(bytes('conteúdo B'), nome, kXlsxMimeType);
      expect(p.basename(a.path), nome);
      expect(p.basename(b.path), nome);
      expect(p.dirname(a.path), isNot(p.dirname(b.path)));
      expect(a.fileName, nome);
      expect(a.byteLength, utf8.encode('conteúdo A').length);
      expect(File(a.path).readAsStringSync(), 'conteúdo A');
      expect(File(b.path).readAsStringSync(), 'conteúdo B');
      expect(pastasDeExportacao(), hasLength(2));
    });

    test('descartar apaga só a própria pasta; a pasta comum e a outra '
        'exportação ficam', () async {
      final a = await files.save(bytes('A'), nome, kXlsxMimeType);
      final b = await files.save(bytes('B'), nome, kXlsxMimeType);
      await files.discard(b);
      expect(File(b.path).existsSync(), isFalse);
      expect(Directory(p.dirname(b.path)).existsSync(), isFalse);
      expect(File(a.path).readAsStringSync(), 'A');
      expect(base.existsSync(), isTrue);
      // Idempotente e sem erro.
      await files.discard(b);
    });

    test('descartar nunca apaga uma pasta que não seja de exportação', () async {
      final solto = File(p.join(base.path, nome))
        ..createSync(recursive: true)
        ..writeAsStringSync('fora de pasta de exportação');
      await files.discard(
        SavedReportFile(
          path: solto.path,
          fileName: nome,
          byteLength: 1,
          mimeType: kXlsxMimeType,
        ),
      );
      expect(solto.existsSync(), isTrue);
      expect(base.existsSync(), isTrue);
    });

    test('falha ao gravar: erro "save" e a pasta da exportação apagada', () async {
      // Um nome que aponta para uma subpasta inexistente faz a gravação
      // falhar depois de a pasta exclusiva ter sido criada.
      await expectLater(
        files.save(bytes('x'), p.join('nao_existe', nome), kXlsxMimeType),
        falhaNa(ReportExportStep.save),
      );
      expect(pastasDeExportacao(), isEmpty);
    });

    test('pasta temporária inutilizável: erro "save"', () async {
      // `relatorios` existe como arquivo: a pasta não pode ser criada.
      File(p.join(tmp.path, 'relatorios')).writeAsStringSync('ocupado');
      await expectLater(
        files.save(bytes('x'), nome, kXlsxMimeType),
        falhaNa(ReportExportStep.save),
      );
    });

    test('sobras antigas (inclusive arquivos abertos externamente) são '
        'limpas na exportação seguinte; pastas recentes não', () async {
      base.createSync(recursive: true);
      final antigo = DateTime.now().subtract(const Duration(days: 2));
      final velha = Directory(p.join(base.path, 'exportacao_velha'))
        ..createSync();
      File(p.join(velha.path, nome))
        ..writeAsStringSync('aberto há dois dias')
        ..setLastModifiedSync(antigo);
      final solto = File(p.join(base.path, 'ExpoGo_antigo.xlsx'))
        ..writeAsStringSync('versão anterior')
        ..setLastModifiedSync(antigo);
      final emUso = Directory(p.join(base.path, 'exportacao_em_uso'))
        ..createSync();
      File(p.join(emUso.path, nome)).writeAsStringSync('em uso');

      await files.save(bytes('nova'), nome, kXlsxMimeType);
      expect(velha.existsSync(), isFalse);
      expect(solto.existsSync(), isFalse);
      expect(File(p.join(emUso.path, nome)).readAsStringSync(), 'em uso');
    });
  });

  group('compartilhar e abrir', () {
    test('compartilhar entrega o arquivo gravado, com o tipo XLSX, e não o '
        'apaga', () async {
      final f = await files.save(bytes('relatório'), nome, kXlsxMimeType);
      final pedido = files.share(f);
      final call = await share.next();
      expect(call.path, f.path);
      expect(call.mimeType, kXlsxMimeType);
      expect(call.contentAtShare, 'relatório');
      call.complete(ShareResultStatus.success);
      expect(await pedido, ReportShareStatus.shared);
      expect(File(f.path).existsSync(), isTrue);
    });

    test('PDF: o tipo do arquivo segue para abrir e compartilhar', () async {
      const pdf = 'ExpoGo_ABCasa_2026_Resumo_20261028_1405.pdf';
      final f = await files.save(bytes('%PDF'), pdf, kPdfMimeType);
      expect(f.mimeType, kPdfMimeType);
      expect(p.extension(f.path), '.pdf');
      final aberto = files.open(f);
      final o = await open.next();
      expect(o.mimeType, kPdfMimeType);
      o.complete('requested');
      expect(await aberto, ReportOpenStatus.requested);
      final compartilhado = files.share(f);
      final c = await share.next();
      expect(c.mimeType, kPdfMimeType);
      expect(c.path, f.path);
      c.complete(ShareResultStatus.success);
      await compartilhado;
    });

    test('resultados do compartilhamento', () async {
      final f = await files.save(bytes('x'), nome, kXlsxMimeType);
      for (final (status, esperado) in [
        (ShareResultStatus.dismissed, ReportShareStatus.dismissed),
        (ShareResultStatus.unavailable, ReportShareStatus.unknown),
      ]) {
        final pedido = files.share(f);
        (await share.next()).complete(status);
        expect(await pedido, esperado);
      }
    });

    test('falha no compartilhamento: erro "share" e o arquivo intacto', () async {
      final f = await files.save(bytes('x'), nome, kXlsxMimeType);
      final pedido = files.share(f);
      (await share.next()).fail(StateError('menu indisponível'));
      await expectLater(pedido, falhaNa(ReportExportStep.share));
      expect(File(f.path).existsSync(), isTrue);
    });

    test('abrir pede ao Android o arquivo gravado com o tipo XLSX', () async {
      final f = await files.save(bytes('x'), nome, kXlsxMimeType);
      final pedido = files.open(f);
      final call = await open.next();
      expect(call.path, f.path);
      expect(call.mimeType, kXlsxMimeType);
      call.complete('requested');
      expect(await pedido, ReportOpenStatus.requested);
      expect(File(f.path).existsSync(), isTrue);
    });

    test('sem aplicativo compatível: "noApp", sem erro', () async {
      final f = await files.save(bytes('x'), nome, kXlsxMimeType);
      final pedido = files.open(f);
      (await open.next()).complete('no_app');
      expect(await pedido, ReportOpenStatus.noApp);
    });

    test('falha ou resposta inesperada ao abrir: erro "open"', () async {
      final f = await files.save(bytes('x'), nome, kXlsxMimeType);
      final falha = files.open(f);
      (await open.next()).fail(StateError('OPEN_FAILED'));
      await expectLater(falha, falhaNa(ReportExportStep.open));
      final estranha = files.open(f);
      (await open.next()).complete('outra coisa');
      await expectLater(estranha, falhaNa(ReportExportStep.open));
      expect(File(f.path).existsSync(), isTrue);
    });
  });

  group('ReportFileSession', () {
    Future<ReportFileSession> sessao() async =>
        ReportFileSession(files, await files.save(bytes('relatório'), nome, kXlsxMimeType));

    test('abrir e compartilhar usam o mesmo arquivo, sem gerar outro', () async {
      final s = await sessao();
      final aberto = s.open()!;
      final o = await open.next();
      o.complete('requested');
      await aberto;
      final compartilhado = s.share()!;
      final c = await share.next();
      c.complete(ShareResultStatus.success);
      await compartilhado;
      expect(o.path, s.file.path);
      expect(c.path, s.file.path);
      expect(pastasDeExportacao(), hasLength(1));
    });

    test('uma ação por vez: a segunda, durante a primeira, não faz nada', () async {
      final s = await sessao();
      final aberto = s.open()!;
      expect(s.isBusy, isTrue);
      expect(s.share(), isNull);
      expect(s.open(), isNull);
      (await open.next()).complete('requested');
      await aberto;
      expect(s.isBusy, isFalse);
      expect(share.received, 0);
      expect(open.received, 1);
    });

    test('fechar sem abrir: o arquivo é apagado na hora', () async {
      final s = await sessao();
      await s.close();
      expect(File(s.file.path).existsSync(), isFalse);
      expect(pastasDeExportacao(), isEmpty);
    });

    test('fechar depois de compartilhar: apagado (o share_plus leu uma '
        'cópia)', () async {
      final s = await sessao();
      final pedido = s.share()!;
      (await share.next()).complete(ShareResultStatus.success);
      await pedido;
      await s.close();
      expect(File(s.file.path).existsSync(), isFalse);
    });

    test('fechar depois de pedir para abrir: o arquivo fica para o '
        'aplicativo externo', () async {
      final s = await sessao();
      final pedido = s.open()!;
      (await open.next()).complete('requested');
      await pedido;
      expect(s.openRequested, isTrue);
      await s.close();
      expect(File(s.file.path).readAsStringSync(), 'relatório');
    });

    test('sem aplicativo ou falha ao abrir: nenhum app lê o arquivo, então '
        'ele é apagado ao fechar', () async {
      final semApp = await sessao();
      final a = semApp.open()!;
      (await open.next()).complete('no_app');
      await a;
      await semApp.close();
      expect(File(semApp.file.path).existsSync(), isFalse);

      final falha = await sessao();
      final b = falha.open()!;
      (await open.next()).fail(StateError('OPEN_FAILED'));
      await expectLater(b, falhaNa(ReportExportStep.open));
      expect(falha.openRequested, isFalse);
      await falha.close();
      expect(File(falha.file.path).existsSync(), isFalse);
    });

    test('fechar durante uma ação espera por ela; depois, nada mais roda', () async {
      final s = await sessao();
      final pedido = s.share()!;
      final call = await share.next();
      var fechou = false;
      final fechando = s.close().then((_) => fechou = true);
      await pumpEventQueue();
      expect(fechou, isFalse);
      expect(File(s.file.path).existsSync(), isTrue);
      call.complete(ShareResultStatus.dismissed);
      await pedido;
      await fechando;
      expect(File(s.file.path).existsSync(), isFalse);
      expect(s.isClosed, isTrue);
      expect(s.open(), isNull);
      expect(s.share(), isNull);
      await s.close(); // idempotente
    });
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

/// Fila de chamadas falsas que só terminam quando o teste manda.
class _Calls<C> {
  final _calls = StreamController<C>();
  late final StreamIterator<C> _it = StreamIterator(_calls.stream);
  int received = 0;

  void add(C call) {
    received++;
    _calls.add(call);
  }

  /// A próxima chamada recebida (espera por ela, sem temporizador).
  Future<C> next() async {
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

class _ShareCall {
  final String path;
  final String? mimeType;

  /// Conteúdo do arquivo no instante em que foi entregue.
  final String contentAtShare;
  final Completer<ShareResult> _done = Completer();

  _ShareCall(this.path, this.mimeType, this.contentAtShare);

  void complete(ShareResultStatus status) =>
      _done.complete(ShareResult('', status));
  void fail(Object error) => _done.completeError(error);
}

class _FakeShare extends _Calls<_ShareCall> {
  Future<ShareResult> call(ShareParams params) {
    final file = params.files!.single;
    final call = _ShareCall(
      file.path,
      file.mimeType,
      File(file.path).readAsStringSync(),
    );
    add(call);
    return call._done.future;
  }
}

class _OpenCall {
  final String path;
  final String mimeType;
  final Completer<String?> _done = Completer();

  _OpenCall(this.path, this.mimeType);

  void complete(String? result) => _done.complete(result);
  void fail(Object error) => _done.completeError(error);
}

class _FakeOpen extends _Calls<_OpenCall> {
  Future<String?> call(String path, String mimeType) {
    final call = _OpenCall(path, mimeType);
    add(call);
    return call._done.future;
  }
}
