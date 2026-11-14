import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../account/buyer_account.dart';
import '../api/api_client.dart';

/// Tipos de evento do contrato de métricas (`POST /api/v1/metricas/
/// {edicao}/eventos`, docs/ExpoGo_Painel_Expositores.md §5).
///
/// - `rotaSolicitada`: toque em "Como chegar" / "Criar rota até aqui";
/// - `navegacaoIniciada`: o comprador começou a seguir a rota;
/// - `chegadaConfirmada`: "Cheguei aqui" no checkpoint **final** — uma
///   confirmação do comprador, nunca prova de presença física;
/// - `visitaMarcada`/`visitaDesmarcada`: marcação manual no Minha Feira,
///   sem relação com a navegação;
/// - favoritos adicionados/removidos.
enum MetricKind {
  rotaSolicitada('rota_solicitada'),
  navegacaoIniciada('navegacao_iniciada'),
  chegadaConfirmada('chegada_confirmada'),
  visitaMarcada('visita_marcada'),
  visitaDesmarcada('visita_desmarcada'),
  favoritoAdicionado('favorito_adicionado'),
  favoritoRemovido('favorito_removido');

  const MetricKind(this.wire);
  final String wire;
}

/// UUID v4 (identificador de evento e de jornada), gerado no aparelho.
String newUuid([Random? random]) {
  final r = random ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String hex(int from, int to) =>
      b.sublist(from, to).map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

/// Fila local de eventos de métricas, num SQLite próprio
/// (`expogo_eventos.db`), separado da base espacial e do banco do
/// visitante (nenhum dado pessoal ou financeiro entra aqui).
///
/// - [record] grava o evento com `event_id` único e o momento real; nunca
///   lança (falhar em registrar nunca atrapalha o uso do app).
/// - [flush] envia, **só com a sessão do app de conta verificada**, em
///   lotes de até 200 por edição. Um evento só sai da fila depois da
///   resposta do servidor: aceito, duplicado (já recebido antes) ou
///   recusado (não muda com reenvio). Sem conta, sem rede ou com o
///   servidor fora do ar, tudo fica para depois. Um 401 encerra a sessão.
/// - Eventos com mais de 89 dias são descartados (o servidor recusa os de
///   mais de 90).
class MetricsQueue extends ChangeNotifier {
  MetricsQueue({required this.opener, this.api, this.account});

  final Future<Database> Function() opener;
  final ApiClient? api;
  final BuyerAccount? account;

  static const int batchSize = 200;
  static const Duration maxAge = Duration(days: 89);

  Database? _db;
  Future<void>? _flushing;
  int _pending = 0;
  DateTime? _lastSent;

  /// Eventos ainda não confirmados pelo servidor.
  int get pending => _pending;
  DateTime? get lastSent => _lastSent;

  static Future<Database> defaultOpen() async {
    final dir = await getDatabasesPath();
    return openDatabase(p.join(dir, 'expogo_eventos.db'), version: 1,
        onCreate: (db, _) => db.execute('''
      CREATE TABLE eventos (
        event_id TEXT PRIMARY KEY,
        edicao TEXT NOT NULL,
        tipo TEXT NOT NULL,
        expositor TEXT NOT NULL,
        publicacao TEXT,
        jornada TEXT,
        ocorrido_em TEXT NOT NULL
      )'''));
  }

  Future<Database> _database() async => _db ??= await opener();

  Future<void> record(MetricKind kind,
      {required String editionId, required String exhibitorCode,
      String? publicationId, String? journeyId, DateTime? at}) async {
    try {
      final db = await _database();
      await db.insert('eventos', {
        'event_id': newUuid(),
        'edicao': editionId,
        'tipo': kind.wire,
        'expositor': exhibitorCode,
        'publicacao': publicationId,
        'jornada': journeyId,
        'ocorrido_em': (at ?? DateTime.now()).toUtc().toIso8601String(),
      });
      await _count(db);
    } on Object catch (e) {
      debugPrint('ExpoGo: evento de métrica não registrado: $e');
    }
  }

  Future<void> _count(Database db) async {
    _pending = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM eventos')) ?? 0;
    notifyListeners();
  }

  /// Envia o que estiver pendente. Seguro para chamar a qualquer momento
  /// (uma execução por vez).
  Future<void> flush() => _flushing ??= _flush().whenComplete(() => _flushing = null);

  Future<void> _flush() async {
    final client = api;
    final token = account?.token;
    if (client == null || token == null) return;
    try {
      final db = await _database();
      final limit = DateTime.now().toUtc().subtract(maxAge).toIso8601String();
      await db.delete('eventos', where: 'ocorrido_em < ?', whereArgs: [limit]);
      final editions = [
        for (final r in await db.rawQuery('SELECT DISTINCT edicao FROM eventos'))
          r['edicao'] as String,
      ];
      for (final edition in editions) {
        while (true) {
          final rows = await db.query('eventos', where: 'edicao = ?', whereArgs: [edition],
              orderBy: 'ocorrido_em', limit: batchSize);
          if (rows.isEmpty) break;
          final response = await client.postJson(['metricas', edition, 'eventos'], {
            'events': [
              for (final r in rows)
                {
                  'event_id': r['event_id'],
                  'kind': r['tipo'],
                  'exhibitor_code': r['expositor'],
                  'occurred_at': r['ocorrido_em'],
                  if (r['publicacao'] != null) 'publication_id': r['publicacao'],
                  if (r['jornada'] != null) 'journey_id': r['jornada'],
                },
            ],
          }, token: token);
          if (response is! Map || response['accepted'] is! int) {
            throw const ApiException('resposta de métricas inválida');
          }
          // Aceitos, duplicados e recusados saem: o servidor respondeu por
          // todo o lote (reenviar não muda nada).
          final ids = [for (final r in rows) r['event_id'] as String];
          await db.delete('eventos',
              where: 'event_id IN (${List.filled(ids.length, '?').join(',')})',
              whereArgs: ids);
          _lastSent = DateTime.now();
          if (rows.length < batchSize) break;
        }
      }
      await _count(db);
    } on ApiException catch (e) {
      if (e.unauthorized) await account?.sessionRejected();
      // Offline ou recusa: os eventos ficam para a próxima tentativa.
      debugPrint('ExpoGo: envio de métricas adiado: ${e.message}');
    } on Object catch (e) {
      debugPrint('ExpoGo: envio de métricas falhou: $e');
    }
  }

  @override
  void dispose() {
    _db?.close();
    super.dispose();
  }
}
