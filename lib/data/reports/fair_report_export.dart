import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/reports/fair_report.dart';
import '../user/minha_feira_store.dart';
import 'fair_report_capture.dart';
import 'fair_report_xlsx.dart';
import 'pdf/report_pdf.dart';
import 'report_kind.dart';

export 'report_kind.dart';

/// O que aconteceu com o compartilhamento do arquivo **já gerado**.
enum ReportShareStatus {
  /// O visitante escolheu um destino.
  shared,

  /// O visitante fechou o compartilhamento sem escolher.
  dismissed,

  /// O sistema não informa o que o visitante fez.
  unknown,
}

/// O que aconteceu com o pedido de abrir o arquivo **já gerado**.
enum ReportOpenStatus {
  /// O Android aceitou o pedido e o entregou a um aplicativo. Não garante
  /// que o aplicativo conseguiu exibir o arquivo.
  requested,

  /// Nenhum aplicativo do aparelho abre o tipo do arquivo (XLSX ou PDF).
  noApp,
}

/// Arquivo do relatório gravado no aparelho, pronto para abrir ou
/// compartilhar. Gerado uma vez; as duas ações usam este mesmo arquivo.
class SavedReportFile {
  final String path;
  final String fileName;
  final int byteLength;

  /// Tipo do arquivo ([kXlsxMimeType] ou [kPdfMimeType]): o mesmo na
  /// abertura e no compartilhamento.
  final String mimeType;

  const SavedReportFile({
    required this.path,
    required this.fileName,
    required this.byteLength,
    required this.mimeType,
  });
}

/// Etapa em que a exportação falhou.
enum ReportExportStep { generate, save, share, open }

/// Falha da exportação, com a etapa em que aconteceu. A interface mostra
/// uma mensagem simples; [cause] vai só para o log.
class ReportExportException implements Exception {
  final ReportExportStep step;
  final Object cause;

  const ReportExportException(this.step, this.cause);

  @override
  String toString() => 'ReportExportException(${step.name}): $cause';
}

/// Grava o arquivo do relatório e o entrega a outros aplicativos. Separado
/// para os testes não dependerem de pasta do sistema nem do Android.
abstract interface class ReportFileHandler {
  /// Grava [bytes] como [fileName], do tipo [mimeType], numa pasta só desta
  /// exportação.
  Future<SavedReportFile> save(
    Uint8List bytes,
    String fileName,
    String mimeType,
  );

  /// Abre o compartilhamento nativo com [file].
  Future<ReportShareStatus> share(SavedReportFile file);

  /// Pede ao Android que abra [file] num aplicativo externo compatível.
  Future<ReportOpenStatus> open(SavedReportFile file);

  /// Apaga [file] e a pasta dele. Melhor esforço: nunca falha.
  Future<void> discard(SavedReportFile file);
}

/// Carrega as fontes dos PDFs.
typedef ReportPdfFontsLoader = Future<ReportPdfFonts> Function();

/// Exporta um relatório ([kind]): captura (só leitura), calcula, gera os
/// bytes e grava o arquivo — **uma vez**, sobre **uma** captura. Abrir e
/// compartilhar ficam com [ReportFileSession], sobre o arquivo devolvido.
///
/// Nada aqui grava no banco do visitante: a captura usa só leituras do
/// [MinhaFeiraStore], e o arquivo vai para a pasta temporária do app. Uma
/// falha de geração (inclusive um relatório grande demais para PDF,
/// [ReportTooLargeException]) chega como [ReportExportStep.generate].
Future<SavedReportFile> exportFairReport({
  required ReportKind kind,
  required MinhaFeiraStore store,
  required ReportFileHandler files,
  ExpositorRowsLoader? loadExpositores,
  DateTime Function() now = DateTime.now,
  ReportPdfFontsLoader loadPdfFonts = loadReportPdfFonts,
}) async {
  final Uint8List bytes;
  final String fileName;
  try {
    final snapshot = await captureFairReport(
      store: store,
      loadExpositores: loadExpositores,
      now: now,
    );
    final report = FairReport.of(snapshot);
    bytes = switch (kind) {
      ReportKind.excel => buildFairReportXlsx(report),
      ReportKind.summary => await buildSummaryPdf(report, await loadPdfFonts()),
      ReportKind.visits => await buildVisitsPdf(report, await loadPdfFonts()),
      ReportKind.finance => await buildFinancePdf(report, await loadPdfFonts()),
    };
    fileName = kind.fileName(snapshot.generatedAt);
  } catch (e) {
    throw ReportExportException(ReportExportStep.generate, e);
  }
  return files.save(bytes, fileName, kind.mimeType);
}

/// O Excel completo (o caminho de antes, agora um caso de
/// [exportFairReport]).
Future<SavedReportFile> exportFairReportExcel({
  required MinhaFeiraStore store,
  required ReportFileHandler files,
  ExpositorRowsLoader? loadExpositores,
  DateTime Function() now = DateTime.now,
}) => exportFairReport(
  kind: ReportKind.excel,
  store: store,
  files: files,
  loadExpositores: loadExpositores,
  now: now,
);

/// O relatório gerado e as ações do visitante sobre ele (abrir,
/// compartilhar), até ele fechar o aviso.
///
/// - Uma ação por vez: enquanto uma está em andamento, outra devolve
///   `null` sem fazer nada (dois toques no mesmo quadro não passam os dois).
/// - Ao fechar ([close]), o arquivo é apagado na hora **se nunca foi pedido
///   para abrir**. O compartilhamento lê uma cópia (o `share_plus` copia o
///   arquivo para a pasta dele antes de abrir o menu), mas o aplicativo que
///   abre o relatório lê **este** arquivo, pela URI concedida, e pode
///   continuar lendo depois de o visitante voltar ao ExpoGo. Por isso,
///   depois de um pedido de abertura, o arquivo fica, e a limpeza de sobras
///   ([PlatformReportFileHandler.staleAfter]) o remove numa exportação
///   seguinte.
class ReportFileSession {
  final ReportFileHandler files;
  final SavedReportFile file;

  bool _openRequested = false;
  bool _closed = false;
  Future<void>? _pending;

  ReportFileSession(this.files, this.file);

  bool get isBusy => _pending != null;
  bool get isClosed => _closed;

  /// Se um aplicativo externo recebeu o pedido de abrir o arquivo.
  bool get openRequested => _openRequested;

  Future<ReportShareStatus>? share() => _run(() => files.share(file));

  Future<ReportOpenStatus>? open() => _run(() async {
    final status = await files.open(file);
    if (status == ReportOpenStatus.requested) _openRequested = true;
    return status;
  });

  /// Encerra a sessão: espera a ação em andamento e apaga o arquivo se
  /// nenhum aplicativo externo foi chamado para abri-lo. Idempotente.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _pending;
    } catch (_) {
      // O erro já foi entregue a quem iniciou a ação.
    }
    if (!_openRequested) await files.discard(file);
  }

  Future<T>? _run<T>(Future<T> Function() action) {
    if (_closed || _pending != null) return null;
    final future = Future.sync(action);
    _pending = future.then<void>((_) {}, onError: (_) {});
    return future.whenComplete(() => _pending = null);
  }
}

/// Uma geração por vez **no app inteiro** — não por tela.
///
/// A trava da tela não basta: o visitante pode sair de Relatórios durante a
/// geração e voltar, e a tela nova é outra instância. Depois da geração, o
/// aviso com "Abrir" e "Compartilhar" é modal sobre o app inteiro, então
/// também não há duas sessões ao mesmo tempo — o que importa porque o
/// `share_plus` não suporta dois compartilhamentos simultâneos no Android
/// (um segundo `share` encerra o primeiro como "unavailable" e apaga a
/// pasta de cópias dele).
class ReportExportGate extends ChangeNotifier {
  bool _busy = false;
  ReportKind? _active;

  bool get isBusy => _busy;

  /// O relatório em geração (para a tela mostrar "Gerando…" só no botão
  /// dele), ou `null`.
  ReportKind? get activeKind => _active;

  /// Executa [task] se nenhuma exportação estiver em andamento — de
  /// **qualquer** relatório, Excel ou PDF —; senão devolve `null` sem
  /// executar nada. A trava é ligada **antes** de qualquer espera — dois
  /// toques no mesmo quadro não passam os dois — e liberada quando a tarefa
  /// termina, com sucesso ou falha.
  Future<T>? tryRun<T>(Future<T> Function() task, {ReportKind? kind}) {
    if (_busy) return null;
    _busy = true;
    _active = kind;
    notifyListeners();
    return Future.sync(task).whenComplete(() {
      _busy = false;
      _active = null;
      notifyListeners();
    });
  }
}

/// A trava do app. Vive enquanto o app vive.
final ReportExportGate reportExportGate = ReportExportGate();

/// Envia os arquivos ao menu nativo de compartilhamento.
typedef ShareFilesFn = Future<ShareResult> Function(ShareParams params);

Future<ShareResult> _shareWithPlugin(ShareParams params) =>
    SharePlus.instance.share(params);

/// Pede ao Android que abra o arquivo em [path] com [mimeType]. Devolve
/// `'requested'` ou `'no_app'`; falhas chegam como exceção.
typedef OpenFileFn = Future<String?> Function(String path, String mimeType);

/// Canal nativo da `MainActivity`: `ACTION_VIEW` com uma URI `content://`
/// do `ReportFileProvider` e permissão temporária de leitura — nunca um
/// caminho `file://`.
const MethodChannel _reportFilesChannel = MethodChannel('expogo/report_files');

Future<String?> _openWithPlatform(String path, String mimeType) =>
    _reportFilesChannel.invokeMethod<String>('open', {
      'path': path,
      'mimeType': mimeType,
    });

/// Arquivos reais do relatório: grava numa pasta **exclusiva desta
/// exportação**, abre o menu nativo de compartilhamento (`share_plus`) e
/// pede ao Android que abra o arquivo num aplicativo externo. Sem internet
/// e sem permissão de armazenamento.
///
/// ## Isolamento
///
/// Cada exportação cria a própria pasta em
/// `<temporários do app>/relatorios/` com [Directory.createTemp] (nome
/// único, criado atomicamente pelo sistema). O arquivo dentro dela mantém o
/// nome público (`ExpoGo_ABCasa_2026_…xlsx`): duas exportações no mesmo
/// minuto têm o mesmo nome, mas nunca o mesmo caminho. Nenhuma exportação
/// apaga a pasta `relatorios` nem a pasta de outra.
///
/// ## Ciclo de vida do arquivo
///
/// - O arquivo fica na pasta da exportação enquanto o aviso "Relatório
///   gerado" está aberto: abrir e compartilhar usam o mesmo arquivo.
/// - Compartilhar não o apaga: o `share_plus` **copia** o arquivo para a
///   pasta de cache dele (`Share.copyToShareCacheFolder`), e é essa cópia
///   que o app de destino lê.
/// - Abrir entrega ao outro aplicativo uma URI `content://` deste arquivo
///   (`ReportFileProvider`, só a pasta `relatorios/` do cache), com
///   permissão temporária de leitura.
/// - Ao fechar o aviso, [ReportFileSession] apaga a pasta se nenhum pedido
///   de abertura foi feito; se foi, ela fica para o aplicativo externo.
/// - Se a gravação falhar, a pasta é apagada na hora.
/// - Sobras (arquivos abertos externamente, exportações interrompidas) são
///   apagadas numa exportação seguinte, depois de [staleAfter]. Esse é um
///   **prazo de retenção em cache**, não uma garantia: o ExpoGo não sabe
///   quando um aplicativo externo terminou de ler o arquivo, e um app que
///   ainda o tenha aberto depois do prazo pode perder o acesso. Por estar
///   no cache do app, o próprio Android também pode remover essas pastas a
///   qualquer momento. A limpeza nunca impede a exportação.
class PlatformReportFileHandler implements ReportFileHandler {
  final Future<Directory> Function() tempDirectory;
  final ShareFilesFn shareFiles;
  final OpenFileFn openFile;
  final DateTime Function() now;
  final Duration staleAfter;

  const PlatformReportFileHandler({
    this.tempDirectory = getTemporaryDirectory,
    this.shareFiles = _shareWithPlugin,
    this.openFile = _openWithPlatform,
    this.now = DateTime.now,
    this.staleAfter = const Duration(hours: 24),
  });

  /// Prefixo das pastas de exportação dentro de `relatorios/`.
  static const String exportDirPrefix = 'exportacao_';

  @override
  Future<SavedReportFile> save(
    Uint8List bytes,
    String fileName,
    String mimeType,
  ) async {
    final Directory exportDir;
    final File file;
    try {
      final base = Directory(
        p.join((await tempDirectory()).path, 'relatorios'),
      );
      await base.create(recursive: true);
      await _deleteStale(base);
      exportDir = await base.createTemp(exportDirPrefix);
      file = File(p.join(exportDir.path, fileName));
    } catch (e) {
      throw ReportExportException(ReportExportStep.save, e);
    }
    try {
      await file.writeAsBytes(bytes, flush: true);
    } catch (e) {
      await _deleteQuietly(exportDir);
      throw ReportExportException(ReportExportStep.save, e);
    }
    return SavedReportFile(
      path: file.path,
      fileName: fileName,
      byteLength: bytes.length,
      mimeType: mimeType,
    );
  }

  @override
  Future<ReportShareStatus> share(SavedReportFile file) async {
    try {
      final result = await shareFiles(
        ShareParams(
          files: [
            XFile(file.path, mimeType: file.mimeType, name: file.fileName),
          ],
          subject: 'Relatório ExpoGo — $kReportFairName',
        ),
      );
      return switch (result.status) {
        ShareResultStatus.success => ReportShareStatus.shared,
        ShareResultStatus.dismissed => ReportShareStatus.dismissed,
        ShareResultStatus.unavailable => ReportShareStatus.unknown,
      };
    } catch (e) {
      throw ReportExportException(ReportExportStep.share, e);
    }
  }

  @override
  Future<ReportOpenStatus> open(SavedReportFile file) async {
    final String? result;
    try {
      result = await openFile(file.path, file.mimeType);
    } catch (e) {
      throw ReportExportException(ReportExportStep.open, e);
    }
    return switch (result) {
      'requested' => ReportOpenStatus.requested,
      'no_app' => ReportOpenStatus.noApp,
      _ => throw ReportExportException(
        ReportExportStep.open,
        StateError('resposta inesperada do Android: $result'),
      ),
    };
  }

  /// Apaga só a pasta exclusiva da exportação (nunca `relatorios/` nem a
  /// pasta de outra).
  @override
  Future<void> discard(SavedReportFile file) async {
    final dir = Directory(p.dirname(file.path));
    if (!p.basename(dir.path).startsWith(exportDirPrefix)) return;
    await _deleteQuietly(dir);
  }

  /// Apaga, dentro de `relatorios/`, o que não muda há mais de
  /// [staleAfter]: pastas de exportações interrompidas e arquivos soltos
  /// da versão anterior (que gravava direto na pasta). Melhor esforço.
  Future<void> _deleteStale(Directory base) async {
    final limit = now().subtract(staleAfter);
    try {
      await for (final entry in base.list(followLinks: false)) {
        try {
          if (_lastChange(entry).isBefore(limit)) {
            await entry.delete(recursive: true);
          }
        } catch (_) {
          // Em uso ou já removida: fica para a próxima vez.
        }
      }
    } catch (_) {
      // Limpeza nunca impede a exportação.
    }
  }

  /// Última modificação de um arquivo, ou do arquivo mais recente de uma
  /// pasta (a pasta vazia vale pela própria data).
  static DateTime _lastChange(FileSystemEntity entry) {
    if (entry is Directory) {
      final files = entry.listSync(recursive: true).whereType<File>();
      if (files.isNotEmpty) {
        return files
            .map((f) => f.lastModifiedSync())
            .reduce((a, b) => a.isAfter(b) ? a : b);
      }
    }
    return entry.statSync().modified;
  }

  static Future<void> _deleteQuietly(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {
      // Fica para a limpeza de sobras.
    }
  }
}
