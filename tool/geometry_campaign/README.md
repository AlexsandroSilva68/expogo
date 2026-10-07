# Campanhas geométricas da base operacional

Ferramenta das correções físicas de corredor feitas depois do M2 (a partir do
M3.2.3B). **Não usa nem altera o `apply_m2.py`**, que é a campanha M2 histórica,
encerrada em pós-L3.

## Modelo

```
baseline pós-M2 (+ traçado vazio do M3.2.3A)  +  delta da campanha  =  base operacional
```

| Conceito | O que é | Onde |
|---|---|---|
| Baseline pós-M2 | estado histórico imutável, reconstruível | commit `af1e402`; `tool/approach_audit/pos_m2_fixture.py` |
| Manifesto da campanha | autoridade sobre o **delta** (só sobre ele) | `lote_m323b.json` |
| CSVs operacionais | artefato materializado que o app consome | `assets/base_espacial/` |
| SQLite | derivado dos CSVs na importação | app |

O `ExpoGo_Grafo.xlsx` é **referência histórica pós-M2**: a campanha não o lê nem o
escreve, e ele não espelha a base operacional.

`arestas_geometria.csv` é **gerado** pela campanha a partir do manifesto (cabeçalho
`id_aresta,ordem,x,y`, coordenada de imagem, pontos intermediários na ordem
origem → destino da aresta). Não é editado à mão; o app só o consome.

## Uso

```
python tool/geometry_campaign/campaign.py status   lote_m323b.json          # BASELINE | APLICADO
python tool/geometry_campaign/campaign.py validate lote_m323b.json          # estado + derivação completa
python tool/geometry_campaign/campaign.py apply    lote_m323b.json          # dry-run
python tool/geometry_campaign/campaign.py apply    lote_m323b.json --write  # grava
python tool/geometry_campaign/campaign.py revert   lote_m323b.json          # dry-run
python tool/geometry_campaign/campaign.py revert   lote_m323b.json --write  # grava
python tool/geometry_campaign/campaign.py recover                           # transação interrompida
```

Códigos de saída: 0 ok; 2 argumentos inválidos; 3 recusado (nada escrito por esta
chamada).

## Campanhas encadeadas

A baseline de uma campanha é a **saída da anterior**:

```
pós-M2  +  M3.2.3B (lote_m323b.json)  +  F5.1A (lote_f51a.json)  +  F5.1B (lote_f51b.json)
       +  F5.1B.1 (lote_f51b1.json)  =  base operacional
```

Revert de uma campanha só é aceito no topo da cadeia (a M3.2.3B não reverte por
baixo da F5.1A: o estado é recusado como desconhecido). Chaves opcionais do
manifesto, ausentes na M3.2.3B (que continua se comportando exatamente igual):

| Chave | Para quê |
|---|---|
| `geometria_herdada` | traçado das campanhas anteriores, mantido nos dois lados (o `arestas_geometria.csv` é gerado inteiro) |
| `arestas_incidentes_peso_mantido` | incidentes que já estavam fora da regra L1 na baseline (ex.: acesso de POI com peso 1, PORTAO): o peso fica, o percurso continua obrigado a ser ortogonal |
| `contagens.controles` | permite mover um nó CONTROLE junto do cruzamento em que está cadastrado |
| `contagens.pois` | permite mover nós POI/POI_WC (ex.: WC026 na Rua 7 leste) |
| `geometria_herdada_alterada` | redefine ou remove traçado herdado, com antes e depois verificados (F5.1B) |
| `protegidos_movidos` | autoriza, um a um (`id`, `y_antes`, `y_depois`, justificativa), protegidos herdados que acompanham a malha por decisão humana — obrigatória sempre que o delta move um protegido herdado |
| `x_antes` / `x_depois` (no nó) | o nó também muda de x; a identidade passa a excluir `x` (F5.1B.1) |
| `arestas_removidas` / `arestas_adicionadas` | topologia: cada aresta com a **linha inteira** do CSV e o traçado; o arquivo é mantido em ordem de id e o revert reconstrói byte a byte (F5.1B.1) |
| `desempilhados` | nó parado que coincidia com um movido e deixa de coincidir — exatamente os movidos, com justificativa (sem a declaração a derivação recusa) |
| `arestas_empilhadas` | aresta que fica com comprimento 0 (ponto empilhado num cruzamento): peso 1, o piso intencional da base |
| `nos_removidos` / `nos_adicionados` | nós com a linha inteira (ordem de id, revert byte a byte); nó removido só sem arestas restantes, nó adicionado só ligado por arestas adicionadas |
| `lado_antes` / `lado_depois` (no nó) + `referencias_alteradas` | o lado cadastrado muda em `nos.csv` e, exatamente igual, em `referencias_ponto.csv` — o 4º arquivo, coberto por hash só nas campanhas que o declaram |

Antes de qualquer escrita, a base resultante inteira passa pelo esquema do importador
do app (`check_schema`): tipos de nó e de aresta, sentidos, pesos positivos, campos
obrigatórios e extremos existentes. Linhas adicionadas fora do esquema já são
recusadas no manifesto (status, validate, apply e revert).

### F5.1A — Anexo Oeste

Rua 5 (y 2230) e Rua 4 (y 2434) entre as Avenidas C e F, medidas na planta. O
cruzamento Rua 5 × Avenida F fica no nível do salão principal (y 2160); a Rua 5 do
anexo sobe pela Avenida F (traçado `[[800, 2230]]`). O manifesto é gerado pelas
decisões primárias de `gerar_lote_f51a.py` (que só lê os CSVs):

```
python tool/geometry_campaign/gerar_lote_f51a.py            # confere o JSON
python tool/geometry_campaign/gerar_lote_f51a.py --write    # regrava
```

### F5.1B — Ala Leste

Rua 8 (y 1727), Rua 7 (y 1880) e Rua 4 (y 2321) entre as Avenidas O e R, medidas na
planta; os cruzamentos da Avenida N ficam na fronteira (degraus ortogonais pela
Avenida N); os 13 pontos de avenida da quadra Rua 8–Rua 7 vão ao novo ponto médio
(1803,5); a Rua 15 Q–R passa pelo vão entre NIX HOUSE e CLEAN TECH e o cruzamento
Rua 15 × Avenida R vai a (2728, 540) — distinto de Rua 14 × Avenida R. ZEIN e
INTERPONTE acompanham a Rua 4 e mantêm os acessos de esquina (validação humana).

Primeira campanha a **alterar traçado herdado**: o manifesto declara, em
`geometria_herdada_alterada`, o traçado ANTES (conferido na baseline) e o DEPOIS
(lista vazia = remoção) — E0163 redefinida, E0724 e E1858 removidas. Apply exige o
antes, revert exige o depois; o peso de cada lado é recalculado pelo percurso
correspondente.

**Ancestralidade.** É conferida pelos hashes, não só pela declaração. Se a baseline
de um manifesto é a saída de uma campanha conhecida (`lote_*.json` ao lado da
ferramenta), `baseline.campanha_anterior` é obrigatória e precisa ser exatamente essa
campanha. Sem o campo, a baseline precisa ser a `BASELINE_INICIAL` reconhecida em
`campaign.py` (pós-M2 + traçado vazio, a raiz da M3.2.3B). Assim, omitir o campo não
faz uma campanha encadeada passar por inicial nem perder a proteção herdada.

**Proteção herdada.** A ferramenta compara os protegidos da campanha anterior
(`baseline.campanha_anterior`, manifesto `lote_*.json` ao lado da ferramenta) com o
delta: todo protegido herdado continua protegido com o mesmo snapshot, ou sai por
entrada própria em `protegidos_movidos` — com `y_antes` igual ao snapshot herdado e
`y_antes`/`y_depois` iguais aos do delta. A declaração é exatamente o conjunto dos
protegidos herdados que o delta move: ausente, vazia, incompleta ou com id extra é
recusada, em apply, revert, status e validate. Aresta protegida só sai da lista se o
delta a tratar. Campanhas que não movem protegido (M3.2.3B, F5.1A) não declaram
nada. Na F5.1B, os cinco autorizados são PA0309, PA0205, PA0206, PA0778 e PA0779
(Rua 4, y 2380 → 2321); o gerador aborta se os protegidos movidos diferirem dos
autorizados.

```
python tool/geometry_campaign/gerar_lote_f51b.py            # confere o JSON
python tool/geometry_campaign/gerar_lote_f51b.py --write    # regrava
```

### F5.1B.1 — validação física da Ala Leste

Correções do teste no Android, medidas na planta (`gerar_lote_f51b1.py`: caixas dos
estandes e faixas dos corredores; as coordenadas são derivadas delas):

- **"Rua 15 × Avenida R" não existe**: a Rua 15 termina na fachada oeste da CLEAN
  TECH e não cruza a Avenida R; a Avenida R ao norte da Rua 14 é faixa sem saída (só o
  PA0254). O nó e as 4 arestas que chegavam nele saem da base (`nos_removidos`).
- **Passagem NIX/CLEAN com identidade própria**: o vão (piso x 2672–2690) liga o fim
  da Rua 15 à Rua 14 em x 2681. Dois nós estruturais mínimos de circulação, do tipo
  CRUZAMENTO só com a rua (sem avenida: o catálogo não os oferece, não se passam por
  rua × avenida e as instruções não os nomeiam):
  - entrada `X|Rua 15|Passagem NIX-CLEAN` (2681, 413), fim da Rua 15;
  - saída `X|Rua 14|Passagem NIX-CLEAN` (2681, 551), na Rua 14, de onde se vai a oeste
    (USUAL UTILIDADES, Avenida Q) e a leste (CLEAN TECH, Avenida R).

  Arestas: E2128 (Rua 15 × Q → entrada, via Rua 15, 87); **E2129 (entrada → saída,
  via "Passagem entre NIX HOUSE e CLEAN TECH", 138, reta)**; a Rua 14 Q–R dividida
  (E2130/E2131); os acessos PA0416/PA0256 religados à saída (E2132/E2133); e E2134
  (PA0255 → entrada, 5). Como a passagem é uma via, a troca de via gera instrução
  pelo gerador (sem frase fixada): "Siga pela Rua 15." → "Vire à esquerda e siga pela
  Passagem entre NIX HOUSE e CLEAN TECH." → "Vire à direita/esquerda e siga pela Rua
  14 …". A regra "curva na mesma via não é instrução" não mudou.
- **PA0255 (CLEAN TECH, Rua 15)**: em x 2686, entre a entrada (2681) e a fachada oeste
  (2691), ligado **só** à entrada (E2134). A ligação direta com Rua 15 × Q (E0801)
  saiu: passava pela entrada sem se ligar a ela e criava o empate frágil E0801 +
  E2129 = E2128 + E2129 (o ponto do expositor virava atalho).
- **Lado da CLEAN TECH** (lido pelo app para dizer o lado do stand): PA0254 "Leste"
  (o stand fica a oeste da Avenida R) e PA0255 "Oeste" (fachada perpendicular à Rua
  15 — stand à frente, frase neutra). Mudado em `nos.csv` e, igual, em
  `referencias_ponto.csv` (`referencias_alteradas`).
- **Coluna a leste da Avenida R**: os pontos de rua de FU XING, LP HOUSE, MAXEB, TT
  BRASIL, SAKÕES e RIO DE OURO estavam no trecho Q–R (x 2661), do outro lado da
  avenida; vão para o corredor a leste de R em frente à fachada, e a ligação com Rua ×
  Q (que atravessava o cruzamento com R) é removida. A Rua 8 não continua a leste de
  R: o ponto Rua 8 da L&T vai ao fim dela, empilhado no cruzamento (E1854, peso 1). A
  Rua 6 a leste de R é a faixa 2048–2077 (o eixo 2041 cai no estande).
- **Pontos de avenida**: TOP ÚTIL, ALLMIX, LP HOUSE, MAXEB (antes todos em 1304, o
  ponto médio do quarteirão) e L&T (1803,5, na SAKÕES) vão ao centro da própria
  fachada. CLEAN TECH: PA0256 no centro da fachada sul.
- **Junto à própria fachada** (`AJUSTE_FACHADA`): no eixo da Avenida R (2728) o ponto
  da TOP ÚTIL ficava a 7 px da LP HOUSE e a 30 da TOP ÚTIL (idem ALLMIX/MAXEB); no
  eixo da Rua 9 (1411) o da TT BRASIL ficava a 58 dela e a 55 da MAXEB, coincidente
  com o da MAXEB. Vão a 7 px da própria fachada — a mesma folga do eixo da Avenida R
  à coluna leste (2735 − 2728) —, ainda no piso: PA0406 e PA0682 em x 2705 (fachada
  2698 + 7), PA0862 em y 1462 (fachada 1469 − 7). LP HOUSE e MAXEB (controles) não
  mudam.

```
python tool/geometry_campaign/gerar_lote_f51b1.py            # confere o JSON
python tool/geometry_campaign/gerar_lote_f51b1.py --write    # regrava
```

`reverter_ate` (em `campaign.py`) reconstrói em memória o estado de qualquer campanha
da cadeia revertendo as de cima — os geradores partem da própria baseline mesmo com
campanhas posteriores aplicadas.

### F5.1C.1 — topologia crítica

Primeira subfase da F5.1C (plano aprovado; as subfases .2/.3/.4 seguem bloqueadas).
`gerar_lote_f51c1.py` → `lote_f51c1.json`, encadeada sobre a F5.1B.1. Só três
problemas, todos medidos na planta:

- **Rua 12 entre J e K**: o bloco do WC ocupa a largura toda do quarteirão (x 1532-1615,
  y 736-911). A E0068 sai; a Rua 12 termina em J e recomeça em K. Os contornos físicos
  (Rua 13 e Rua 11 entre J e K) já existiam — nenhum traçado artificial, nenhum nó novo.
- **Rua 16 P–Q / Avenida Q / JMD**: em y 291 o JMD ocupa x 2505-2533 e a parede diagonal
  começa em x 2584; em x 2594 o piso só começa em y 302. O falso cruzamento
  `X|Rua 16|Avenida Q` (2594, 291) sai com as 9 arestas dele (E0139, E0464, E1503, E1850,
  E0022, E0467, E1847, E2066, E2067) e mais a E1848. Entra o nó de circulação
  `X|Avenida Q|Fim norte` (2594, 320; só com a avenida, não selecionável), que recebe a
  Avenida Q (E2137), a GRUPO MB pela avenida (E2138, ponto não movido) e os WCs externos
  WC007/WC008 (E2140/E2141, mesma reta de antes). A JMD pela Avenida Q (PA0780) vai a
  7 px da face leste do próprio JMD (2540, 285), com gancho ortogonal pelo triângulo de
  piso sob a parede (E2139), lado "Leste". A JMD pela Rua 16 (PA0781) fica como está.
- **CLINK IMPORT**: a E1270 (até a Rua 14 x R, por cima da Rua 13 x R) vira E2135 (Rua 13
  x R) + E2136 (Rua 12 x R), os cruzamentos do próprio trecho. A linha desenhada é a mesma.

```
python tool/geometry_campaign/gerar_lote_f51c1.py            # confere o JSON
python tool/geometry_campaign/gerar_lote_f51c1.py --write    # regrava
```

### Conferência local contra a planta

`validar_planta.py` mede cada aresta desenhada sobre a planta oficial (local, fora
do git) e conta trechos sobre stands. Sem a planta ela recusa (código 4) e os
testes que a usam são pulados; os testes normais não dependem dela.

O oráculo de fachada (`--fachadas`, F5.1B.1) confere se cada ponto de aproximação
encara, na direção do `lado` cadastrado, um estande **só do próprio expositor**:
acusa ponto sem fachada à frente e estande encarado por expositores diferentes
(ponto no lugar do vizinho). É triagem determinística sobre a imagem — no mapa todo
ele lista achados preexistentes para revisão humana.

Triagens da F5.1B.1 final (não são verdade absoluta: a decisão é humana, e a
triagem nunca autoriza edição automática da base):

- `--ambiguidade` (com a planta): ponto **mais perto do stand do outro lado do
  corredor** que do próprio (o pin parece do vizinho) e empate em corredor largo;
- `--semantica` (só a base): curva > 45° **dentro** de uma aresta (vértice do
  traçado; numa CORREDOR o gerador não a anuncia), CORREDOR cujo nome (Rua/Avenida)
  não descreve a direção do trecho, e pontos coincidentes de expositores com fachadas
  opostas.

```
python tool/geometry_campaign/validar_planta.py [--detalhe]
python tool/geometry_campaign/validar_planta.py --fachadas [--xmin 2594]
python tool/geometry_campaign/validar_planta.py --ambiguidade [--xmin 2594]
python tool/geometry_campaign/validar_planta.py --semantica
```

### Proveniência do APK (regra)

**Nenhum teste Android de campanha espacial é válido se os assets espaciais dentro do
APK instalado não tiverem os hashes da versão em teste.** Na F5.1B.1 a investigação
no aparelho rodou um APK antigo (F5.1B) com a working tree já na F5.1B.1. Antes de
registrar qualquer resultado de aparelho:

```
python tool/geometry_campaign/conferir_apk.py --adb                       # APK instalado
python tool/geometry_campaign/conferir_apk.py build/app/outputs/flutter-apk/app-release.apk
```

O script compara o SHA-256 de `nos.csv`, `arestas.csv`, `arestas_geometria.csv` e
`referencias_ponto.csv` dentro do APK (`assets/flutter_assets/…`) com a `saida` do
manifesto (padrão `lote_f51c1.json`, a versão em teste; `--manifesto` para outro) e com a
working tree.
A certificação completa exige os **quatro** hashes no manifesto e os quatro assets no APK:
manifesto que não versiona algum deles (ex.: `lote_f51b.json`, só três) ou inválido é
recusado, nunca ignorado. Saída 0 = conforme; 1 = divergente (o teste não vale); 2 = erro. Só leitura.

## Manifesto

Por registro, a identidade estrutural completa — nó: todos os campos menos `y`;
aresta: `origem`, `destino`, `tipo`, `via`, `sentido` (o `id` da aresta sozinho não
basta) —, valor antes e depois, traçado e justificativa. Além disso: as arestas
incidentes que **não** mudam de peso (auditadas), o snapshot dos nós e arestas
protegidos (retidos, PA0668, GS INTERNACIONAL, ZEIN, INTERPONTE), contagens,
convenção de coordenadas, regra do peso, evidências e os SHA-256 de entrada e saída
dos arquivos da campanha: os três CSVs do grafo (nos, arestas, arestas_geometria)
e, na campanha que o declara (F5.1B.1), também `referencias_ponto.csv` — quatro
arquivos. Base atual: 1.100 nós (166 CRUZAMENTO estruturais, 164 cruzamentos
selecionáveis) e 2.117 arestas.

## Garantias

- **Estado reconhecido por hash e por registro.** Só `BASELINE` (hashes de entrada
  e todos os registros no "antes") ou `APLICADO` (hashes de saída e todos no
  "depois"). Parcial, adulterado ou desconhecido é recusado, nomeando o motivo.
- **Apply** recusa reaplicação; **revert** recusa o que não for exatamente o estado
  posterior — antes de escrever, prova que cada campo autorizado está no valor
  "depois" e que nada mais difere da saída esperada.
- **Só campos autorizados mudam:** `y` dos nós e `peso` das arestas do manifesto, e o
  traçado gerado. As demais linhas são mantidas byte a byte (conferido).
- **Tudo o que é derivado é recalculado** a partir da baseline e das decisões
  primárias (novas coordenadas e traçados): conjunto de arestas incidentes, peso
  L1 de cada uma (no formato do valor anterior), ortogonalidade (nenhuma aresta
  incidente fica diagonal), contagens e hashes. Divergência do manifesto = recusa.
- A regra "peso = L1 do percurso físico" vale **só para as arestas da campanha**;
  não é imposta à base inteira.

## Transação e recuperação

Os arquivos da campanha — três (nos, arestas, arestas_geometria) até a F5.1B;
**quatro** na F5.1B.1, com `referencias_ponto.csv` — são trocados um a um, todos
dentro da mesma transação (não é atômico entre arquivos):

1. temporários (`.m3tmp`) e backups (`.m3bak`) duráveis;
2. journal `assets/base_espacial/.m3transaction.json` em `PREPARED`, com os
   hashes antes/depois de cada arquivo;
3. troca de cada arquivo, conferindo antes que ele ainda é o "antes";
4. conferência do resultado, journal `COMMITTED`, limpeza.

Exceção tratada no meio → rollback imediato ao "antes". Processo interrompido →
qualquer comando seguinte recusa (resíduo) até `recover`:

- `PREPARED`: cada arquivo volta ao "antes" — só se estiver no "antes" (nada a
  fazer) ou no "depois" com backup íntegro; qualquer outro hash é **conflito**,
  nada é sobrescrito e o journal fica para intervenção humana;
- `COMMITTED`: confere que todos os arquivos da campanha (três ou quatro) estão
  no "depois" e limpa;
- sem journal: remove só temporários/backups/lock (os oficiais não foram tocados).

Um lock (`.m3lock`, criação exclusiva) impede duas operações simultâneas. Lock
órfão sem processo: conferir `status` e remover o arquivo à mão. Resíduos do
`apply_m2` também bloqueiam a campanha (resolver com `apply_m2.py --recover`).

## Testes

```
python -m unittest discover -s tool/geometry_campaign -p "test_*.py" -v
```

Escrevem só em cópias temporárias da baseline pós-M2 (do Git); a working tree é só
lida, nos testes de integridade operacional (`pós-M2 + M3.2.3B = working tree` e
`revert(working tree) = pós-M2`).
