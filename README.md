<p align="center">
  <img src="tool/identidade/icone_preview.png" alt="Ícone do ExpoGo" width="140">
</p>

<h1 align="center">ExpoGo</h1>

<p align="center">
  Navegação indoor <b>offline</b> com orientação guiada para feiras de negócios.<br>
  Trabalho de Conclusão de Curso — Sistemas de Informação (UNIP) · Estudo de caso: ABCasa Fair
</p>

---

## O problema

Em feiras B2B de grande porte, com centenas de expositores em pavilhões extensos, o visitante
perde tempo localizando estandes. Um mapa estático exige que ele mesmo descubra onde está e
trace o caminho. As soluções comerciais de navegação interna, em geral, dependem de
infraestrutura instalada (beacons, QR Codes) e de conexão.

## A solução

O **ExpoGo** é um aplicativo móvel que leva o visitante da origem ao destino escolhido,
**sem GPS, sem beacons, sem QR Codes e sem internet durante a navegação**.

- A planta do pavilhão é um **grafo navegável** (1.100 nós e 2.112 arestas na edição `abcasa-2026`).
- A rota é calculada **no próprio aparelho**, com preferência pelo trajeto de **menos mudanças de via**.
- O avanço é feito por **checkpoints confirmados pelo usuário** ("Cheguei aqui"): o app nunca
  finge saber a posição exata do visitante.
- Dois modos acompanham a **mesma** navegação: **Mapa** (planta, rota e progresso) e **Câmera/HUD**
  (seta 2D sobre a câmera).
- Se algo sai do esperado, o recurso **"Preciso de ajuda"** corrige a origem, bloqueia uma via ou
  trecho e refaz a rota.

## Telas do aplicativo

<p align="center">
  <img src="docs/imagens/busca.png" alt="Busca por ruas e avenidas" width="250">
  &nbsp;
  <img src="docs/imagens/minha_feira.png" alt="Minha feira: favoritos, visitas, gastos e relatórios" width="250">
  &nbsp;
  <img src="docs/imagens/chegada.png" alt="Tela de chegada ao destino" width="250">
</p>

<p align="center"><sub>Busca de destino · Minha feira · Chegada ao destino</sub></p>

> As telas com a planta oficial da ABCasa não foram incluídas aqui, porque a planta não tem autorização de redistribuição.

## Como funciona

```mermaid
flowchart LR
    A[Origem e destino<br/>pontos cadastrados] --> B[Roteamento local<br/>grafo + A*]
    B --> C[RoutePlan]
    C --> D[CheckpointSession]
    D --> E{{NavigationSessionController<br/>estado único}}
    E --> F[Modo Mapa]
    E --> G[Modo Câmera / HUD]
    F -.->|Cheguei aqui| D
    G -.->|Cheguei aqui| D
```

Trocar de modo **não recalcula a rota** nem perde checkpoints já confirmados.

## Arquitetura

```mermaid
flowchart TB
    subgraph App["App Flutter — offline-first"]
        UI[Mapa · Câmera/HUD · Minha feira]
        DOM[Domínio: grafo, roteamento, instruções]
        DB[(SQLite local)]
        UI --> DOM --> DB
    end
    subgraph Servidor["Backend — FastAPI"]
        API[API REST]
        PAINEL[Painéis: administrador e expositores]
        PG[(PostgreSQL)]
        API --- PG
        PAINEL --- PG
    end
    App -->|"pacote de dados da edição (sob demanda)"| API
```

O servidor publica e sincroniza os dados da edição. **Ele não participa do cálculo de rota nem
da navegação**, que seguem funcionando sem rede depois da sincronização.

## Resultados medidos

Roteamento com tolerância de custo em relação ao caminho de custo mínimo (Dijkstra), em
100 pares de origem e destino sorteados com semente fixa (2026):

```mermaid
xychart-beta
    title "Mudanças de via por rota (média)"
    x-axis ["Dijkstra", "0%", "1%", "2%", "5%", "10%"]
    y-axis "Mudanças de via" 0 --> 3
    bar [2.71, 1.82, 1.76, 1.69, 1.54, 1.39]
```

| Indicador | Resultado |
|---|---|
| Mudanças de via com tolerância de 2% | 1,82 → **1,69** (Dijkstra: 2,71) |
| Acréscimo médio de custo a 2% | **0,138%** (máximo: 1,923%) |
| Tempo de cálculo no celular (2%) | média **4,494 ms** · p95 **7,904 ms** |
| Testes automatizados (7/12/2026) | **1.946** aprovados por rodada |
| Cobertura de linhas (grafo e roteamento) | **92,91%** |
| Teste de usabilidade (n = 4, bancada, modo avião) | **100%** das tarefas concluídas sem ajuda |

A amostra de usabilidade é pequena; os limites do estudo estão descritos no TCC e em
[`docs/avaliacao_tcc/`](docs/avaliacao_tcc/).

## Tecnologias

| Camada | Tecnologia |
|---|---|
| App | Flutter 3 · Dart · SQLite (`sqflite`) · `camera` · `sensors_plus` |
| Roteamento | Grafo + A*/Dijkstra em Dart, executado no aparelho |
| Backend | FastAPI (Python) · PostgreSQL · Alembic |
| Painéis | Administrador e expositores (HTML/Jinja2) |
| Assistente | "Pergunte ao ExpoGo" (IA, só no servidor, responde com a base publicada) |

## Como executar

**App (Flutter)**

```bash
flutter pub get
flutter run            # dispositivo Android conectado
flutter test           # testes automatizados
```

**Backend**

```bash
cd backend
python -m venv .venv && .venv/Scripts/activate
pip install -r requirements.txt
```

Detalhes de configuração, variáveis de ambiente e painéis em [`backend/README.md`](backend/README.md).

> A planta oficial da ABCasa (`assets/map/`) é uma cópia local, sem autorização de
> redistribuição, e **não está neste repositório**. Sem ela, o app roda, mas o mapa não exibe a
> imagem da planta.

## Estrutura do repositório

```
lib/        app Flutter (core, domain, data, features)
backend/    API FastAPI, painéis e migrações
assets/     base espacial (CSVs) e fontes
tool/       ferramentas: campanhas de geometria, benchmark, usabilidade
test/       testes do app
docs/       documentação técnica, decisões (ADR), requisitos e avaliação do TCC
```

## Documentação

- [Documentação técnica](docs/ExpoGo_Documentacao_Tecnica.md)
- [Requisitos](docs/requisitos_v2.md) · [Decisões arquiteturais](docs/ExpoGo_Decisoes_A_B_C.md)
- [Pacote de edição (ADR-F53-001)](docs/ExpoGo_ADR_F53_001.md)
- [Avaliação do TCC](docs/avaliacao_tcc/) · [Log de desenvolvimento](docs/log_desenvolvimento.md)

## Limitações conhecidas

- Não há localização contínua: a posição lógica é o **último checkpoint confirmado**.
- O peso das arestas é custo relativo da planta, **não metros**; o app não exibe distância nem ETA.
- Validação no pavilhão da feira e homologação da sincronização em produção ainda estão pendentes.

---

<p align="center">Projeto acadêmico · UNIP · Sistemas de Informação</p>
