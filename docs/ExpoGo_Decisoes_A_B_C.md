# ExpoGo — Decisões arquiteturais (base espacial nova)

Documento de decisão para anexar ao `CLAUDE.md`. Fecha os três conflitos levantados na
auditoria da Fase 0.

---

## A) O peso das arestas não é metro

O peso de uma aresta é **custo geométrico relativo**, em unidades da planta.

- Renomear `distanceMeters` → `weight` (ou `custoRelativo`) em `GraphEdge`
- Renomear a coluna `distancia_metros` no schema
- **Remover a exibição de metros na UI** (`route_planner_screen.dart:176`)
- Atualizar `CLAUDE.md` §7, que hoje define `GraphEdge` como "distância aproximada em metros"

A planta é o desenho de um pavilhão real e portanto tem escala — mas a escala não está
declarada nela. Afirmar metros seria inventar um número.

Calibração física fica como **pesquisa futura e externa ao grafo**. Se um dia for medida,
vive na camada de apresentação, nunca no modelo espacial.

---

## B) O Módulo 5 atual não entra no novo fluxo

A navegação nova usa **checkpoint confirmado pelo usuário** como posição lógica. Não usa
estimativa por passos.

Não tentar salvar o Módulo 5 via calibração peso→metros. Isso reintroduziria exatamente a
dependência que motivou a mudança de arquitetura.

> Nota: foi considerada uma comparação por proporção — *percorrido / esperado* — supondo que
> ela dispensaria a calibração. **Não dispensa.** Os dois valores precisam estar na mesma
> unidade, e não há razão fisicamente significativa entre metros do pedômetro e unidades de
> planta sem o fator de conversão. Além disso, o problema observado no `TYPE_STEP_COUNTER`
> não é erro sistemático constante: há atraso e atualização em lote, que normalização
> proporcional nenhuma corrige.

**O que se aproveita do Módulo 5:** orientação, detecção de mudança relevante de direção,
debounce, níveis de alerta. Passos podem entrar como **evidência fraca de possível desvio**,
nunca como medida de progresso.

**Progresso na UI:** por etapa — `Etapa 2 de 4` — e não por porcentagem de deslocamento.
É o que se sabe objetivamente.

O Módulo 5 atual é implementação experimental da estratégia anterior. Não integrar ao novo
roteamento até ser redesenhado.

---

## C) Eixo Y: converter na importação, preservando a coordenada de imagem

Os CSVs trazem coordenadas de imagem, com **+y para baixo**. O domínio do ExpoGo usa
**+y para cima**, convenção já validada fisicamente no Módulo 4 (`compassAngleToMathAngle`).

**Converter apenas na fronteira:**

```
yApp = maxY - yCsv
```

A reflexão vertical não altera distâncias relativas — só a orientação do eixo. Tudo a
jusante (roteamento, instruções, sensores) continua com a convenção testada.

**Preservar a coordenada de imagem.** Criar um `SpatialCoordinateTransform` explícito com
os dois sentidos:

```
coordenada de imagem (x, y↓)  ↕  coordenada de domínio (x, y↑)
```

A renderização da rota sobre a planta usa a conversão inversa. Sem isso, alguém vai
perguntar daqui a meses por que o ponto aparece espelhado no mapa.

### Consequência para a Fase 3 — atenção

Com a conversão, o sinal do produto vetorial **inverte** em relação ao que está escrito no
prompt V2:

| | Convenção |
|---|---|
| Coordenada de imagem (+y para baixo) | cross > 0 → **direita** |
| Domínio ExpoGo (+y para cima) | cross > 0 → **esquerda** |

O prompt V2 diz *"y cresce para baixo, então cruz positivo = direita"*. Isso vale para o CSV
cru. **Depois da conversão, vale o inverso.** Se isso passar despercebido, as instruções
trocam esquerda por direita de forma sistemática — e o erro é consistente, portanto difícil
de notar em teste isolado.

---

## Organização dos arquivos

Nem tudo precisa viajar dentro do APK.

```
assets/
  base_espacial/
    nos.csv
    arestas.csv

docs/
  base_espacial/
    ExpoGo_ABCasa_Base_Espacial_VALIDADA.xlsx
    ExpoGo_ABCasa_POIs_Zonas_Barreiras.xlsx
    ExpoGo_Referencias_Ponto.xlsx
    ExpoGo_Grafo.xlsx
```

> Nota: este documento propunha originalmente `data/source/` para as
> planilhas. A estrutura adotada no repositório é `docs/base_espacial/`, e
> este trecho foi atualizado para refletir a árvore real (nenhum arquivo foi
> movido).

Só os CSVs são declarados no `pubspec.yaml`. As planilhas são fonte de desenvolvimento e
validação. Se o app precisar de outros dados em runtime — rótulos da tela de origem, zonas
dos POIs — gerar CSV ou JSON a partir das planilhas, não embutir Excel.

---

## Linhas para o CLAUDE.md

1. O peso das arestas representa custo geométrico relativo, não metros.
2. A navegação usa checkpoints confirmados pelo usuário como posição lógica.
3. O pedômetro não é requisito para progressão automática da rota.
4. Sensores são evidência auxiliar de possível desvio, não medida de progresso.
5. Dados importados da planta usam eixo Y de imagem; o domínio converte para +Y para cima,
   com transformação explícita e reversível.
6. O Módulo 5 atual é experimental, da estratégia anterior, e não se integra ao novo
   roteamento até ser redesenhado.
