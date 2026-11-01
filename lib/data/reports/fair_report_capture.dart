import '../../domain/reports/fair_report.dart';
import '../base_espacial/catalogo_rows.dart';
import '../user/minha_feira_store.dart';

/// Lê os expositores do catálogo (para completar localização e categoria).
typedef ExpositorRowsLoader = Future<List<ExpositorCatalogRow>> Function();

/// Captura a foto dos dados do visitante para os relatórios.
///
/// **Só leitura.** Usa apenas os getters do [MinhaFeiraStore] — nenhum
/// método que grave — e lê todas as listas de uma vez, antes de qualquer
/// espera: o store troca o estado em memória inteiro a cada gravação, então
/// a foto nunca mistura dois momentos.
///
/// O catálogo ([loadExpositores]) só **complementa**: região, referência
/// próxima e a categoria que a visita não tiver gravado. Sem catálogo (ou se
/// ele falhar), esses campos ficam ausentes — o relatório continua com o
/// que o visitante registrou.
Future<FairReportSnapshot> captureFairReport({
  required MinhaFeiraStore store,
  ExpositorRowsLoader? loadExpositores,
  DateTime Function() now = DateTime.now,
}) async {
  final generatedAt = now();
  final favorites = store.favorites;
  // Pendentes e realizadas juntas, na ordem gravada de "Minhas visitas".
  final visits = [...store.planned, ...store.visited]
    ..sort((a, b) => a.order.compareTo(b.order));
  final expenses = store.expenses;
  final budget = store.budgetCents;

  final catalog = <String, ExpositorCatalogRow>{};
  if (loadExpositores != null) {
    try {
      for (final row in await loadExpositores()) {
        catalog[row.idExpositor] = row;
      }
    } catch (_) {
      // Complemento indisponível: localização e categoria do catálogo ficam
      // ausentes, sem impedir o relatório.
      catalog.clear();
    }
  }

  return FairReportSnapshot(
    generatedAt: generatedAt,
    favorites: [
      for (final f in favorites)
        if (f.kind == SavedPlaceKind.expositor)
          ReportFavorite(expositorId: f.id, name: f.name),
    ],
    visits: [
      for (final v in visits)
        ReportVisit(
          expositorId: v.place.id,
          name: v.place.name,
          visited: v.visited,
          category: _present(v.place.category) ??
              _present(catalog[v.place.id]?.categoria),
          region: _present(catalog[v.place.id]?.regiao),
          nearbyReference: _present(catalog[v.place.id]?.referenciaProxima),
        ),
    ],
    // O store lista do mais recente ao mais antigo; o relatório, em ordem
    // cronológica.
    expenses: [
      for (final e in expenses.reversed)
        ReportExpense(
          id: e.id,
          description: e.description,
          expositorId: e.expositor?.id,
          expositorName: e.expositor?.name,
          expositorCategory: e.expositor == null
              ? null
              : _present(catalog[e.expositor!.id]?.categoria),
          valueCents: e.valueCents,
          registeredAt: e.createdAt,
        ),
    ],
    budgetCents: budget,
  );
}

String? _present(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
