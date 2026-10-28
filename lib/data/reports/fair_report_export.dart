import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/reports/fair_report.dart';
import '../user/minha_feira_store.dart';
import 'fair_report_capture.dart';
import 'fair_report_xlsx.dart';

/// Tipo MIME do XLSX.
const String kXlsxMimeType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/// O que aconteceu com o compartilhamento do arquivo **já gerado**.
enum ReportShareStatus {
  /// O visitante escolheu um destino.
  shared,

  /// O visitante fechou o compartilhamento sem escolher.
  dismissed,

  /// O sistema não informa o que o visitante fez.
  unknown,
}

/// Arquivo gerado e entregue ao compartilhamento.
class ExportedReport {
  final String fileName;
  final int byteLength;
  final ReportShareStatus status;

  const ExportedReport({
    required this.fileName,
    required this.byteLength,
    required this.status,
  });
}

/// Etapa em que a exportação falhou.
enum ReportExportStep { generate, save, share }

/// Falha da exportação, com a etapa em que aconteceu. A interface mostra
/// uma mensagem simples; [cause] vai só para o log.
class ReportExportException implements Exception {
  final ReportExportStep step;
  final Object cause;

  const ReportExportException(this.step, this.cause);

  @override
  String toString() => 'ReportExportException(${step.name}): $cause';
}

/// Grava o arquivo e o oferece ao visitante. Separado para os testes não
/// dependerem de pasta do sistema nem do compartilhamento do Android.
abstract interface class ReportFileSharer {
  /// Grava [bytes] como [fileName] e abre o compartilhamento.
  Future<ReportShareStatus> share(Uint8List bytes, String fileName);
}

/// Exporta o Excel completo do relatório: captura (só leitura), calcula,
/// gera os bytes e compartilha.
///
/// Nada aqui grava no banco do visitante: a captura usa só leituras do
/// [MinhaFeiraStore], e o arquivo vai para a pasta temporária do app.
Future<ExportedReport> exportFairReportExcel({
  required MinhaFeiraStore store,
  required ReportFileSharer sharer,
  ExpositorRowsLoader? loadExpositores,
  DateTime Function() now = DateTime.now,
}) async {
  final Uint8List bytes;
  final String fileName;
  try {
    final snapshot = await captureFairReport(
      store: store,
      loadExpositores: loadExpositores,
      now: now,
    );
    bytes = buildFairReportXlsx(FairReport.of(snapshot));
    fileName = fairReportExcelFileName(snapshot.generatedAt);
  } catch (e) {
    throw ReportExportException(ReportExportStep.generate, e);
  }
  final status = await sharer.share(bytes, fileName);
  return ExportedReport(
    fileName: fileName,
    byteLength: bytes.length,
    status: status,
  );
}

/// Uma exportação por vez **no app inteiro** — não por tela.
///
/// A trava da tela não basta: o visitante pode sair de Relatórios durante a
/// geração e voltar, e a tela nova é outra instância. E o `share_plus` não
/// suporta dois compartilhamentos ao mesmo tempo no Android: um segundo
/// `share` encerra o primeiro como "unavailable" (`ShareSuccessManager`) e
/// apaga a pasta de cópias dele (`Share.clearShareCacheFolder`).
class ReportExportGate extends ChangeNotifier {
  bool _busy = false;

  bool get isBusy => _busy;

  /// Executa [task] se nenhuma exportação estiver em andamento; senão
  /// devolve `null` sem executar nada. A trava é ligada **antes** de
  /// qualquer espera — dois toques no mesmo quadro não passam os dois — e
  /// liberada quando a tarefa termina, com sucesso ou falha.
  Future<T>? tryRun<T>(Future<T> Function() task) {
    if (_busy) return null;
    _busy = true;
    notifyListeners();
    return Future.sync(task).whenComplete(() {
      _busy = false;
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

/// Compartilhamento real: grava o arquivo numa pasta **exclusiva desta
/// exportação** e abre o menu nativo (`share_plus`). Sem internet e sem
/// permissão de armazenamento.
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
/// - A pasta da exportação é apagada quando o compartilhamento **retorna**
///   (qualquer resultado) ou falha. No Android isso é seguro: antes de abrir
///   o menu, o `share_plus` **copia** o arquivo para a pasta de cache dele
///   (`Share.copyToShareCacheFolder`), e é essa cópia que o app de destino
///   lê.
/// - Se a gravação falhar, a pasta é apagada na hora.
/// - Sobras de exportações interrompidas (app encerrado no meio) são
///   apagadas na exportação seguinte, só depois de [staleAfter] — muito
///   além da duração de qualquer exportação, então nunca a pasta de uma
///   exportação em andamento. Essa limpeza nunca impede a exportação.
class PlatformReportFileSharer implements ReportFileSharer {
  final Future<Directory> Function() tempDirectory;
  final ShareFilesFn shareFiles;
  final DateTime Function() now;
  final Duration staleAfter;

  const PlatformReportFileSharer({
    this.tempDirectory = getTemporaryDirectory,
    this.shareFiles = _shareWithPlugin,
    this.now = DateTime.now,
    this.staleAfter = const Duration(hours: 24),
  });

  /// Prefixo das pastas de exportação dentro de `relatorios/`.
  static const String exportDirPrefix = 'exportacao_';

  @override
  Future<ReportShareStatus> share(Uint8List bytes, String fileName) async {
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
    try {
      final result = await shareFiles(
        ShareParams(
          files: [XFile(file.path, mimeType: kXlsxMimeType, name: fileName)],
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
    } finally {
      await _deleteQuietly(exportDir);
    }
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
