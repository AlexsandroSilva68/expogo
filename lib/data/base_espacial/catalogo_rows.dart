/// Linhas dos três CSVs de **catálogo/apresentação** da base espacial.
///
/// Separação de responsabilidades (contrato da regeneração):
///
/// ```
/// grafo      -> nos.csv, arestas.csv
/// catálogo   -> expositores.csv, pois.csv, referencias_ponto.csv
/// ```
///
/// O catálogo existe para a camada de apresentação: nomes amigáveis, busca,
/// categorias, rótulos reconhecíveis. **Nada aqui participa do roteamento.**
/// O grafo continua sendo a única representação navegável.
///
/// `nome_curto` pertence a este catálogo e **não** ao `GraphNode`.
library;

/// Uma linha de `expositores.csv`.
///
/// Não guarda a lista de pontos de aproximação: essa relação é obtida pelo
/// grafo, por `GraphNode.idExpositor == id`. Persistir a lista aqui
/// duplicaria informação que já existe nos nós e poderia divergir dela.
class ExpositorCatalogRow {
  /// `EXP001`..`EXP372`. Mesmo id usado em `nos.csv/id_expositor`.
  final String idExpositor;

  final String nome;
  final String? categoria;
  final String? regiao;
  final String? referenciaProxima;

  const ExpositorCatalogRow({
    required this.idExpositor,
    required this.nome,
    required this.categoria,
    required this.regiao,
    required this.referenciaProxima,
  });

  @override
  String toString() => 'ExpositorCatalogRow($idExpositor, $nome)';
}

/// Uma linha de `pois.csv`.
///
/// **Fonte canônica cadastral de `modelo_wc`.** `nos.csv` também carrega o
/// campo, como projeção necessária ao grafo em tempo de navegação — os dois
/// precisam concordar, e a validação cruzada obrigatória garante isso na
/// interseção dos ids.
///
/// Nem todo POI do catálogo tem nó roteável: parte deles fica na zona
/// pública, cuja circulação a planta disponível não representa. Essa
/// distinção é explícita, nunca silenciosa.
class PoiCatalogRow {
  /// Identidade do POI (`WC001`, `POI002`...). **Nunca** `nomeCurto`.
  final String idPoi;

  /// Nome técnico, para rastreabilidade.
  final String nome;

  /// Nome de apresentação. Pode repetir entre POIs — módulos adjacentes
  /// equivalentes compartilham o mesmo rótulo de propósito. **Não é
  /// identidade.**
  final String? nomeCurto;

  final String? tipoFuncional;
  final String? zona;

  /// Classificação cadastral do banheiro (`TERMINAL`/`INTERIOR`), quando
  /// aplicável.
  final String? modeloWc;

  /// Via de acesso cadastrada. Vazia é um valor legítimo: há banheiros com
  /// acesso lateral pelo corredor, que não são terminal de via nenhuma.
  final String? viaAcesso;

  final String? rua;
  final String? avenida;

  const PoiCatalogRow({
    required this.idPoi,
    required this.nome,
    required this.nomeCurto,
    required this.tipoFuncional,
    required this.zona,
    required this.modeloWc,
    required this.viaAcesso,
    required this.rua,
    required this.avenida,
  });

  @override
  String toString() => 'PoiCatalogRow($idPoi, $nome)';
}

/// Uma linha de `referencias_ponto.csv`.
///
/// É o que permite perguntar "onde você está?" sem expor id técnico: o
/// [rotuloApp] é uma referência humana do tipo
/// "Rua 11 — entre a Avenida P e a Avenida Q — ao lado de ZEEK".
class ReferenciaPontoRow {
  /// Nó do grafo a que esta referência corresponde. Precisa existir em
  /// `nos.csv`.
  final String idNo;

  final String idPonto;
  final String? idExpositor;
  final String? via;
  final String? lado;

  /// Rótulo amigável exibido ao visitante.
  final String rotuloApp;

  const ReferenciaPontoRow({
    required this.idNo,
    required this.idPonto,
    required this.idExpositor,
    required this.via,
    required this.lado,
    required this.rotuloApp,
  });

  @override
  String toString() => 'ReferenciaPontoRow($idNo, "$rotuloApp")';
}
