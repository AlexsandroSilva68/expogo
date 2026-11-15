import '../api/api_client.dart';

/// Um lugar da base devolvido pelo assistente (já conferido pelo servidor).
class AssistantPlace {
  const AssistantPlace({
    required this.kind,
    required this.code,
    required this.name,
    this.detail,
  });

  /// `expositor` ou `poi`.
  final String kind;
  final String code;
  final String name;
  final String? detail;

  /// Ids do catálogo do app que podem ser este lugar (um ponto de interesse
  /// pode ser `poi:` ou `wc:`).
  List<String> get catalogIds => kind == 'expositor'
      ? ['expositor:$code']
      : ['poi:$code', 'wc:$code'];

  static AssistantPlace? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = raw['tipo'], code = raw['codigo'], name = raw['nome'];
    if (kind is! String || code is! String || name is! String) return null;
    if (kind != 'expositor' && kind != 'poi') return null;
    final detail = raw['detalhe'];
    return AssistantPlace(
      kind: kind,
      code: code,
      name: name,
      detail: detail is String && detail.isNotEmpty ? detail : null,
    );
  }
}

/// Resposta do "Pergunte": texto curto e os lugares da base.
class AssistantAnswer {
  const AssistantAnswer(this.text, this.places);

  final String text;
  final List<AssistantPlace> places;
}

/// "Pergunte" do app: manda a pergunta ao backend, que consulta o Gemini
/// com a base publicada da edição e devolve só lugares que existem nela.
///
/// Precisa de internet. Só a pergunta vai ao servidor — nada da conta,
/// favoritos, visitas ou gastos.
class AssistantService {
  AssistantService(this.api);

  final ApiClient api;

  /// Perguntas maiores que isto o servidor recusa.
  static const int maxQuestion = 300;

  Future<AssistantAnswer> ask(String editionId, String question) async {
    final json = await api.postJson(['assistente', editionId], {'pergunta': question});
    if (json is! Map || json['resposta'] is! String) {
      throw const FormatException('resposta do assistente fora do formato');
    }
    final places = json['lugares'] is List
        ? [
            for (final raw in json['lugares'] as List)
              ?AssistantPlace.fromJson(raw),
          ]
        : <AssistantPlace>[];
    return AssistantAnswer(json['resposta'] as String, places);
  }
}
