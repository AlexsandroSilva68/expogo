# Base espacial ExpoGo — regeneração

Substitui os CSVs anteriores e acrescenta os catálogos de apresentação.

## Arquivos

| Arquivo | Linhas | Papel |
|---|---|---|
| `nos.csv` | 1.099 | grafo espacial |
| `arestas.csv` | 2.127 | grafo espacial |
| `expositores.csv` | 372 | catálogo de apresentação |
| `pois.csv` | 70 | catálogo de apresentação |
| `referencias_ponto.csv` | 885 | rótulos amigáveis dos pontos de aproximação |
| `arestas_geometria.csv` | 9 (8 arestas) | traçado físico das arestas — gerado por campanha (M3.2.3B) |

Separação: **o grafo sabe onde as coisas estão; o catálogo sabe o que elas são e como
mostrá-las.** `nome_curto` vive só em `pois.csv`, nunca em `nos.csv`.

## Base operacional desde o M3.2.3B

```
baseline pós-M2  +  delta de cada campanha geométrica  =  base operacional (CSVs)
```

- **Baseline pós-M2:** estado histórico imutável (commit `af1e402`), reconstruível
  pelo `apply_m2.py` a partir do PRE-L0. As planilhas continuam fonte histórica e de
  desenvolvimento dessa baseline; o `ExpoGo_Grafo.xlsx` é **referência histórica
  pós-M2** — não espelha as campanhas geométricas e não é atualizado por elas.
- **Manifesto da campanha** (`tool/geometry_campaign/lote_*.json`): autoridade sobre
  o **delta** — nós, arestas e traçados autorizados, com identidade estrutural,
  valores antes/depois e justificativa. Não é a fonte da base inteira.
- **CSVs operacionais** (`assets/base_espacial/`): o artefato materializado que o app
  consome. `arestas_geometria.csv` (traçado físico, `id_aresta,ordem,x,y` em
  coordenada de imagem) é **gerado** pela campanha — não editar à mão.

Campanha aplicada: **M3.2.3B** (Rua 7 central, G→N, e transição N→O). Aplicar,
reverter e conferir só pela ferramenta: `python tool/geometry_campaign/campaign.py
status|validate|apply|revert|recover lote_m323b.json` (ver o README dela).

## O que mudou em relação à base anterior

### Consistência cadastral

`modelo_wc` aparece em `nos.csv` **e** em `pois.csv`. A reclassificação foi aplicada nos
dois — não existe divergência entre eles. Verificado por validação cruzada.

As contagens diferem por um motivo legítimo:

| Arquivo | TERMINAL | INTERIOR | Por quê |
|---|---|---|---|
| `nos.csv` | 21 | 11 | só os 32 banheiros que entram no grafo |
| `pois.csv` | 21 | 18 | os 39 módulos, incluindo os 7 da zona pública |

Os 7 da faixa sul não são roteáveis — a planta não desenha a circulação daquela área — mas
permanecem no catálogo para consulta.

### Reclassificação de três banheiros

`WC023`, `WC024` e `WC027` deixam de ser `TERMINAL` e passam a `INTERIOR`.

- **WC023 e WC024** — tiras verticais na parede oeste, com acesso lateral pelo corredor.
  Não são fim de via. A `Via de Acesso` vazia estava correta. Geometria inalterada.
- **WC027** — tinha duas vias de acesso e grau 2. Um banheiro alcançável por duas ruas não
  é terminal. **Posição e pesos das arestas mudaram** — ver a causa raiz abaixo.

  Deslocamento medido na reimportação: `x: 2848 → 2728`, ou seja **dx = −120, dy = 0**.
  A alteração ocorreu **apenas no eixo X**.

Os outros **21 `TERMINAL` foram auditados** com critério topológico — grau 1, vizinho é o
extremo da via, nó deslocado além do cruzamento — e todos passaram. Nenhum outro muda.

### Causa raiz do peso incorreto do WC027

Não foi erro de digitação nem simples inconsistência cadastral: foi uma **premissa
estrutural não verificada no gerador**.

O gerador deslocava os nós `TERMINAL` 120 unidades para fora da malha e atribuía esse
mesmo 120 como **custo fixo** às arestas do nó deslocado. A premissa implícita era:

```
um nó TERMINAL possui exatamente uma aresta de acesso
```

Isso valia para os terminais legítimos, de acesso único — mas nunca era validado. O WC027
violava a premissa, com **duas vias de acesso e grau 2**. Resultado: as duas arestas
receberam `peso = 120`, embora uma delas tivesse distância L1 real de **459**.

A regeneração corrigiu fazendo o peso refletir a distância geométrica em todos os casos:

| Aresta | Conexão | Antes | Depois | L1 real |
|---|---|---|---|---|
| `E2089` | `WC027 ↔ X\|Rua 4\|Avenida R` (Rua 4) | 120 | **339,0** | 339,0 |
| `E2088` | `WC027 ↔ X\|Rua 6\|Avenida R` (Rua 6) | 120 | **1** | 0,0 → piso intencional |

É o argumento prático a favor das validações estruturais e topológicas: o cadastro
concordava consigo mesmo, e só a conferência contra a geometria expôs o problema.

### Semântica das colunas `rua` e `avenida`

Essas colunas trazem as **vias de acesso**, não um endereço de cruzamento. Antes, a lista
inteira caía em `avenida`, o que produzia `avenida = "Rua 6, Rua 4"` no WC027 — ruas numa
coluna de avenida.

Agora as vias são separadas pelo tipo: entradas `Rua N` vão para `rua`, entradas
`Avenida X` vão para `avenida`. Nenhum nó tem mais coluna trocada.

**Alcance medido na reimportação: 438 nós**, mais amplo do que se previa inicialmente:

| Tipo | Nós | Padrão |
|---|---|---|
| APROXIMACAO | **414** | `avenida = "Rua N"` → `rua = "Rua N"` (100% uniforme) |
| POI | 14 | lista mista dividida por tipo |
| POI_WC | 10 | mesmo padrão; os outros 22 já estavam corretos |

Os 414 nós de aproximação tinham exatamente o mesmo defeito dos POIs — uma Rua guardada na
coluna `avenida`.

A mudança é **exclusivamente cadastral/semântica**. Verificado na regressão que ela não
alterou coordenadas, conectividade, endpoints, pesos nem geometria de aresta.

### `rotulo` é texto técnico, não fonte de verdade

A coluna `rotulo` do `nos.csv` guarda o nome técnico do nó e é usada pelo
`RouteInstructionRenderer` como fallback quando não recebe `destinationLabel`. Tem uso
estrutural, então foi preservada como está.

Ela pode divergir dos campos estruturados — o WC023 tem
`rotulo = "WC Rua 9 / Avenida G"` com `rua` vazia, porque o rótulo é herdado do nome
cadastral e a coluna `rua` reflete a via de acesso. **A fonte estruturada prevalece.**
Nenhuma regra deve derivar rua, avenida, via de acesso ou roteamento do texto do rótulo.

### WC023 e WC024 — o que "Rua 9" significa

`nome_curto = "Banheiro — Rua 9 / Avenida G"` é **apresentação**, derivada das colunas
`rua` e `avenida` do catálogo de POIs.

`via_acesso` continua **vazia** nos dois, como validado. A Rua 9 não entrou em roteamento,
geometria nem instrução: as arestas E2084 e E2085 usam `via = Avenida G`.

A hipótese antiga de tratar a Rua 9 como via de acesso segue descartada.

### Correção do gerador

A `Via de Acesso` validada manualmente agora prevalece sempre que estiver preenchida,
seja o banheiro `TERMINAL` ou `INTERIOR`. Antes, um `INTERIOR` caía no endereço e
descartava a via validada — foi o que aconteceu com o WC027, que chegou a perder o
acesso pela Rua 4.

### IDs de aresta não são estáveis entre regenerações

`E0001`…`E2127` são atribuídos **sequencialmente, pela ordem de enumeração do gerador**.
Não são identificadores espaciais.

Nesta regeneração, **293 das 2.127** passaram a designar outra conexão. `E0001` era
`Rua 16/Av I ↔ Rua 16/Av J` (peso 221) e passou a ser `Rua 10/Av G ↔ Rua 10/Av H`
(peso 174).

Consequência prática: **comparar bases por `Edge.id` produz um diff inteiramente falso** —
a primeira tentativa de regressão acusou "todas as arestas mudaram". A identidade estrutural
correta para comparação é:

```
par não ordenado de endpoints + via
```

respeitando o multigrafo, e desambiguando adicionalmente se algum dia essa chave deixar de
ser única. Refeita a comparação sobre ela, o diff real apareceu: duas arestas.

IDs determinísticos ficam registrados como **possível melhoria futura do gerador**. O
benefício agora não justifica o diff nem o risco para o MVP.

### Parsing de CSV — regra metodológica

Estes CSVs devem ser interpretados por **parser compatível com quoting**. Campos textuais
contêm vírgulas entre aspas — por exemplo
`"WC Rua 16 / Avenida K — módulo oeste, sobre TOPMAX"`.

Nunca usar para validação estrutural:

- `split(',')`
- `awk` baseado em vírgulas
- regex que suponha a posição física das vírgulas

O mesmo problema já apareceu **três vezes** neste projeto, sempre produzindo uma conclusão
errada que *parecia* correta. Vale para produção, teste e diagnóstico.

## Impacto na reimportação

| Arquivo | Muda? | O quê |
|---|---|---|
| `nos.csv` | sim | `modelo_wc` de 3 nós; posição de 1 (WC027) |
| `arestas.csv` | sim | peso das 2 arestas do WC027 |
| demais | novos | — |

Totais permanecem **1.099 nós e 2.127 arestas**. Alcançabilidade: 1.099 de 1.099 a partir
dos 3 portões.

**Testes que vão acusar mudança, e devem acusar:**

- contagem `TERMINAL` / `INTERIOR`: era 24 / 8, passa a **21 / 11**
- teste de auditoria "21 válidos / 3 inválidos": deixa de ter inválidos — agora são
  **21 `TERMINAL`, todos coerentes**
- regressão de peso por aresta: as 2 arestas do WC027

Não são regressões. São o efeito esperado da reclassificação.

## Contrato dos catálogos

### `expositores.csv`

Chave `id_expositor` = `EXP001`…`EXP372`, os mesmos IDs já presentes em `nos.csv`.

A relação com os pontos de aproximação **não é duplicada aqui**. Obtém-se por consulta:

```
Expositor EXP001
   → nós com id_expositor == EXP001
   → { P|PA0001, P|PA0002, ... }
   → MulticriteriaRouter(destinationIds: {...})
```

Isso preserva o comportamento validado na Fase 2: o usuário escolhe o expositor, todos os
pontos viram candidatos, o roteador decide globalmente. O visitante nunca vê `P|PAxxxx`.

### `pois.csv`

`nome` é o técnico, para rastreabilidade. `nome_curto` é para a interface.

Regra dos banheiros: `Banheiro — {rua} / {avenida}`, com sufixo de módulo quando existe —
`(oeste)`, `(junto ao IBC)`. POIs com nome já amigável são preservados: Praça de
Alimentação, Boulevard de Doces, Água e Café.

**Seis pares de banheiros compartilham o mesmo `nome_curto`.** São módulos gêmeos no mesmo
cruzamento, sem nada na fonte que os distinga:

```
WC007 / WC008   Banheiro — Rua 16 / Avenida Q
WC015 / WC016   Banheiro — Rua 13 / Avenida L
WC017 / WC018   Banheiro — Rua 11 / Avenida J
WC019 / WC020   Banheiro — Rua 13 / Avenida Q
WC023 / WC024   Banheiro — Rua 9 / Avenida G
WC028 / WC038   Banheiro — Rua 4 / Avenida P
```

Isso é intencional. `nome_curto` **não é identidade** — a identidade é `id_poi`.

O agrupamento por `nome_curto` deve acontecer na **camada de catálogo**, que resolve
"opção apresentada → um ou mais `id_poi` → um ou mais `destinationIds`" e entrega o
conjunto ao roteador — exatamente como já se faz com expositores de vários pontos de
aproximação. O visitante não escolhe entre dois módulos adjacentes; o roteador escolhe
globalmente.

Não fazer esse `groupBy` dentro de widget: é regra de catálogo, não de apresentação.

Não acrescentar sufixo numérico `(1)` / `(2)` — seria ruído sem informação.

### `referencias_ponto.csv`

Os 885 rótulos legíveis para a tela de confirmação de origem, já desambiguados para stands
grandes:

```
Rua 8 — entre a Avenida I e a Avenida J — lado da Rua 9
Rua 8 — entre a Avenida I e a Avenida J — lado da Rua 7
```

`id_no` liga direto ao `id` de `nos.csv`; `id_ponto` é o identificador curto (`PA0001`).

## Integridade verificada

- 372 expositores no catálogo, 372 referenciados em nós — nenhum sobrando dos dois lados
- 885 referências, todas apontando para nós existentes
- alcançabilidade 1.099 / 1.099
- nenhuma aresta atravessando barreira ou região sem corredor

## `modelo_wc` — fonte canônica e validação cruzada

```
pois.csv  → fonte canônica cadastral
nos.csv   → projeção necessária ao grafo/navegação/instruções
```

A duplicação existe por responsabilidades diferentes, não por acidente. **Nenhuma lógica de
produção escolhe qual arquivo "vence"**: divergência reprova a importação, sem gravar nada,
nomeando o id divergente.

A validação opera sobre a **interseção dos ids**, nunca sobre os totais — comparar totais
acusaria falsa divergência, já que 7 banheiros do catálogo não têm nó roteável:

```
32 comparados · 32 consistentes · 0 divergências
```

## Estado final validado na reimportação

| Item | Valor |
|---|---|
| nós | 1.099 |
| arestas | 2.127 |
| expositores | 372 |
| POIs | 70 — **46 roteáveis**, **24 só cadastrais** |
| referências | 885 |
| alcançabilidade | 1.099 / 1.099 |
| testes | **287 passando** |

Também verificado:

- **nenhuma rota real de regressão foi alterada** — os casos de referência produzem Dmin,
  peso, número de mudanças, ponto escolhido e sequência de vias idênticos aos de antes;
- **o algoritmo de roteamento não foi alterado.**
