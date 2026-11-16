# Auditoria de rotas, POIs e instruções — 2026-11-15

Escopo: dados realmente usados pelo app, que são o pacote embutido em
`assets/base_espacial/` (revisão 1 da `abcasa-2026`, a mesma publicada), e
a planta oficial `assets/reference/PLANTA-ABCASA-2026.png`, usada só como
referência visual. Nenhum dado certificado foi alterado. Toda divergência
espacial abaixo é **para validação humana** (regra do projeto: a planta
confirma ou sinaliza, nunca edita a base).

## 1. Fontes dos dados

| Dado | Fonte usada pelo app | Observação |
|---|---|---|
| Grafo (nós, arestas) | `assets/base_espacial/nos.csv`, `arestas.csv`, `arestas_geometria.csv` | Pacote certificado (hash no `manifest.json`) |
| POIs e banheiros | `assets/base_espacial/pois.csv` (70 registros) | Igual à planilha `ExpoGo_ABCasa_POIs_Zonas_Barreiras.xlsx` (aba POIS) |
| Planta | `assets/map/planta_abcasa_2026.png` | Mesmo enquadramento da planta de referência |
| Atualização | Revisão publicada no backend (sincronização) | Qualquer correção de dado exige uma **revisão nova**, preparada no painel e publicada pelo autor |

## 2. POIs: cadastro × planta × grafo

- **No cadastro:** 70 registros, sendo 31 serviços (`POI001`–`POI031`) e
  39 banheiros (`WC001`–`WC039`). Os 70 aparecem na pesquisa do app.
- **Com nó no grafo (rota possível):** 46, sendo 14 serviços e 32
  banheiros. Todos da zona **FEIRA**.
- **Sem nó (só cadastro, sem "Como chegar"):** 24.
  - Serviços: POI001, POI005–POI008, POI011–POI019 e POI025–POI027.
  - Banheiros: WC030–WC036, da zona **PÚBLICA**, fora da área de
    expositores e do grafo da feira.
  - O app recusa a rota com a mensagem "ainda não está disponível para
    navegação". É o comportamento já previsto e testado (ex.: WC033).
- **Ausentes:** nenhum. Um primeiro relato desta auditoria apontou
  WC029–WC039 como ausentes, mas era erro de leitura parcial do arquivo, e
  o `pois.csv` tem os 70.
- **Duplicados:** 4 pares de módulos gêmeos com o mesmo nome e o nó no
  mesmo ponto. **Corrigido no app** (ver 5.3).
  - WC007/WC008
  - WC015/WC016
  - WC023/WC024
  - WC028/WC038
- **Café e água:** um ponto só (POI003, "AGUA E CAFÉ ABCasa Fair", Rua 11 ×
  Avenida K), na planta, no cadastro e na planilha. O autor informa que no
  evento havia pelo menos três. Como os outros dois não estão na planta
  oficial, ficam de fora por decisão do autor (2026-11-15).

## 3. Banheiros terminais verificados

Os 21 banheiros cadastrados como `TERMINAL` com nó foram conferidos um a
um: coordenada, aresta de acesso, peso e recorte da planta. São WC001–WC014,
WC025, WC026, WC028, WC029, WC037, WC038 e WC039.

- **Acesso coerente**, com a rota terminando no fim do corredor, junto ao
  módulo: WC001, WC003–WC006, WC009, WC011–WC014, WC025, WC026 e
  WC028/029/038.
- **Para validação humana** (sem alteração; a posição exata não é
  determinável com segurança pela imagem):

| POI | O que a planta sugere | Possível ajuste (a validar) |
|---|---|---|
| WC007/WC008 | O nó (2594, 171) fica além dos módulos "WC" (≈ x 2539–2623, y 205–303), do lado de fora da parede diagonal; a linha atravessa os módulos | Nó de chegada junto à porta do módulo (≈ y 300) |
| WC037 | O nó (2135, 2280) cai dentro do bloco "Relacionamento com o Associado" | Reposicionar no acesso real do módulo "WC" correspondente |
| WC002 | Nome "sobre ROZAC", mas o nó está no fim da Avenida M; o módulo sobre ROZAC fica perto da Avenida L | Confirmar qual módulo é o WC002 e o acesso |
| WC010 | O símbolo WC fica do outro lado da parede diagonal da Praça, a ≈ 150 unidades do nó | Confirmar o acesso real |
| WC039 | Acesso em diagonal com peso 120, menor que a distância L1 de 165 | Conferir o peso e o traçado |

## 4. Arestas de acesso com nome de via incompatível

Na base, corredores de **Rua são horizontais** (925 arestas) e de
**Avenida, verticais** (1.070), sem exceção. Dez arestas de acesso quebram
a regra:

- **E2076/E2077 (WC017) e E2080/E2081 (WC020):** horizontais, com via
  "Avenida J/K/Q/R".
- **E2089 (WC027):** vertical, com via "Rua 4".
- **E2118/E2119 (POI028), E2121 (POI029) e E2124/E2125 (POI030):**
  verticais, com via "Rua".

**Efeito no app:** a instrução podia nomear uma via que o visitante não
percorre. O caso mais visível foi o WC017, "Continue pela Avenida K", para
um trecho ao longo da Rua 11. **Mitigado no app** (ver 5.2). A correção do
dado (o campo `via` dessas arestas) fica para uma revisão nova, depois de
validada.

Também é inconsistência de dado (não afeta o resultado, porque o roteador
é Dijkstra exato, sem heurística): acessos com peso menor que a distância
L1 (POI002, POI028–POI030, WC039).

## 5. Correções feitas no app (código)

1. **Chegada em banheiro terminal sem nome.**
   - Antes: "Vire à direita e siga pela Avenida K até o fim."
   - Depois: "Vire à direita e siga pela Avenida K até o fim: Banheiro —
     Rua 16 / Avenida K (oeste)."
   - A regra de quando dizer "até o fim" não mudou. Sem nome de
     apresentação, o texto continua igual.
2. **Acesso final em linha reta com via errada.**
   - Antes: "Continue pela Avenida K até Banheiro — Rua 11 / Avenida J."
   - Depois: "Continue em frente até Banheiro — Rua 11 / Avenida J."
   - Só vale para o trecho final formado apenas por acesso e seguindo
     reto. Segmentação, checkpoints e roteamento não mudaram.
3. **Gêmeos duplicados nas listas.** `PlaceCatalog.listPoiDestinations`
   junta os módulos com mesmo nome e mesmo ponto. Ela é usada na escolha
   de destino, na busca global e no mapa de planejamento. `listPois`
   continua sendo a listagem cadastral completa.

## 6. Matriz de testes

`test/domain/instructions/poi_route_matrix_real_base_test.dart` cobre 184
rotas reais: os 46 POIs e banheiros com nó, a partir de 4 origens
espalhadas (leste, centro, centro-oeste e sudoeste). Em todas, a rota
termina no nó do destino, nunca passa por outro POI, banheiro ou controle,
a última frase cita o destino e nenhuma frase fala em metros, minutos ou
"perto de você".

## 7. O que não foi encontrado

- **Distâncias:** o app não mostra distância nem tempo, por decisão de
  projeto (§7.1, §11.1).
- **Rotas no grafo:** nenhuma rota termina antes do destino ou num nó
  errado.
- **Direita e esquerda:** nenhum erro nas rotas da matriz. Elas usam o
  sentido real do percurso (`RoutePhysicalPath`).
- **"Serviço mais próximo":** a função não existe no app.
