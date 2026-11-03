# F5.3.2A — contrato legado e cenários futuros

Referências: ADR-F53-001 D2/D4/D6 e §4; RF47; RN20.
Baseline do schema: `b7283aa`. Nenhuma migração de produção implementada.

## Executáveis agora

`legacy_user_database_test.dart` cria exclusivamente arquivos fictícios em
diretórios temporários exclusivos por teste e fecha as conexões antes da limpeza.
Não usa `getDatabasesPath`, assets, banco do aparelho nem banco compartilhado
in-memory. O helper não cria backups.

| Cenário | Evidência exigida |
|---|---|
| Schema v0 congelado | Comparação com banco vazio criado pelo store atual, incluindo SQL das constraints e índices |
| Reabertura | Duas aberturas sem alterar schema, registros brutos, timestamps, nulos, preferências ou sequência |
| Favoritos/visitas | Entidades fictícias, categorias nulas, visita realizada, ordem com lacunas |
| Gastos/orçamento/voz | IDs 7/23, total 12346 centavos, orçamento 50001, voz ligada, preferência desconhecida preservada |
| Sequência histórica | ID 90 inserido e apagado; próximo gasto deve receber 91, não 24 |
| Legado parcial | Só favoritos existe, com dados; helper não “conserta” tabelas ausentes |
| Estrutura desconhecida | Coluna BLOB e tabela adicional com dado preservado |
| Store v0 × legado parcial | Store atual cria as 3 tabelas ausentes vazias, preserva favoritos, versão 0 |
| Store v0 × estrutura desconhecida | Store atual abre sem erro; snapshot bruto (coluna/tabela extras, dados, versão) inalterado |
| Versão zero | Callback onCreate vê tabelas existentes; onUpgrade não é chamado |
| Exceção no callback | DDL e UPDATE fictícios desfeitos, versão permanece zero |

As duas últimas sondas demonstram o comportamento do sqflite/FFI instalado,
não a migração futura nem recuperação após encerramento do processo. A sonda
de exceção faz o sqflite registrar `error Bad state: falha fictícia no
callback during open, closing...` na saída: é esperado, não é falha.

**Caracterizações do store v0, a substituir na B (não apagar).** Os testes
"Schema v0 congelado", "Reabertura", "Sequência histórica" e os dois "Store v0
× …" descrevem o `MinhaFeiraStore` **atual**. Quando a B fizer o store migrar
para v1, eles deixam de valer **por desenho**, e não por regressão. A troca
precisa preservar a cobertura:

- "Schema v0 congelado" **não** pode passar a comparar a fixture com o
  próprio SQL de `legacySchema` que a criou: seria tautológico. O teste
  substituto precisa de **expectativas independentes**, escritas literalmente
  no teste, e não derivadas de `legacySchema`:
  - **colunas de cada tabela** via `PRAGMA table_info`: nome, tipo,
    `notnull`, `dflt_value` e posição na chave;
  - **chaves:** `(tipo, id)` em `favoritos`, `id_expositor` em `visitas`,
    `chave` em `preferencias`, e `id INTEGER PRIMARY KEY AUTOINCREMENT` em
    `gastos` (com `sqlite_sequence` presente);
  - **constraints verificadas por comportamento:** `valor_centavos <= 0`,
    `NOT NULL` nulo e PK duplicada são rejeitados; `visitado` assume o
    padrão 0;
  - **o esquema completo:** só as 4 tabelas, mais `sqlite_sequence`;
  - o teste atual (comparação com o store v0) fica registrado como a
    evidência original de que essas expectativas descrevem o v0 real;
- "Reabertura" e "Sequência histórica" viram M01, M02 e M04;
- "Store v0 × parcial/desconhecida" viram M06 e M07, com a política decidida
  na B. O comportamento atual registrado aqui (completar as tabelas ausentes;
  aceitar estrutura extra) é a linha de base, não a política.

Ficam como estão: as fixtures, os dois testes de forma (parcial e
desconhecida) e as duas sondas do sqflite.
A sonda bem-sucedida promove apenas a versão de um banco descartável:
esse banco NÃO é uma fixture v1 nem deve ser usado como tal.

## Pendentes — não contabilizar como testes aprovados

Não há testes vazios ou skips que simulem cobertura. Os casos abaixo deverão
ser ligados à API real da migração em B/C, sem copiar seu algoritmo no teste.

| ID | Preparação | Resultado obrigatório | Dependência |
|---|---|---|---|
| M01 | Fixture completa v0 | Todas as colunas antigas iguais, edição abcasa-2026, versão 1, chaves do ADR | B/C: abertura/migração |
| M02 | Fixture com ID histórico 90 excluído | sqlite_sequence preservada; próximo ID 91 | B/C |
| M03 | Orçamento ausente/presente; voz 0/1; chave desconhecida | Orçamento por edição, voz global e preferências preservadas | B/C |
| M04 | Reabrir v1 duas vezes | Nenhuma duplicação ou transformação adicional | B/C |
| M05 | Banco novo | Criação direta v1, vazio e válido | B/C |
| M06 | Fixture parcial | Política explícita; nunca apagar dados ou marcar v1 indevidamente | B: decidir recuperação ou recusa |
| M07 | Fixture desconhecida | Recusa controlada sem perda nem promoção da versão | B |
| M08 | Falha após cópia, ALTER, comparação e antes do commit | Rollback integral: schema, dados, sequência e versão | B/C: pontos de falha |
| M09 | Encerrar processo durante migração, reabrir | Estado anterior ou v1 completa, nunca parcial | B/C: teste em processo separado |
| M10 | Mesmo idLocal em duas edições | Favoritos/visitas independentes; gastos/total/orçamento isolados | C: store por edição |
| M11 | Remover gasto da outra edição; reordenar visitas | Nenhum registro da outra edição alterado, MAX(ordem) por edição | C |
| M12 | Voz alterada em uma edição | Mesma preferência global ao trocar edição | C |
| M13 | Expositor ausente no catálogo | Favorito, visita e gasto mantidos, sem FK destrutiva | B/C |
| M14 | Escrita aguardando abertura; close/dispose durante migração | Sem publicação parcial, erro explícito, conexão fechada | B/C |
| M15 | Backup parcial/divergente, falha de cópia, WAL com dados | Sem migração sem backup consistente; backup anterior não sobrescrito | B: backup |

Para M01/M08 comparar dados SQL brutos, não modelos que reinterpretam campos.
Preservar também criado_em, ordem, visitado, nomes copiados e nulos. A comparação
de integridade após rollback é lógica; não pressupor bytes SQLite idênticos.
Para M10/M11 não criar schema v1 improvisado nesta etapa: isso validaria apenas
uma implementação paralela de teste. Nenhum cenário pendente autoriza iniciar B/C.

## F5.3.2C — migrador v1 isolado (Blocos A e B, 2026-11-02)

Contrato v1 aprovado com ressalvas, sondas N16 (desktop) e H8 (Android 15)
concluídas. Implementação **isolada**: nada no app chama o migrador; o
`MinhaFeiraStore` e o `main.dart` continuam no fluxo v0. A tabela de
pendências acima fica como registro; esta seção diz o que já tem teste.

Arquivos: `lib/core/fair_edition.dart` (edição única),
`lib/data/user/user_database_v1_sql.dart` (SQL literal),
`user_database_v1_migrator.dart`, `user_database_marker.dart`,
`user_database_v1_protocol.dart`, especificação v1 em
`user_database_schema.dart` e classificação v1 no inspetor
(`v1SemContrato` deu lugar a `v1Completo`/`v1Divergente`).

| ID | Situação | Teste |
|---|---|---|
| M01 | Coberto | `user_database_v1_migrator_test.dart` — M01 |
| M02 | Coberto (seq 90 → próximo id 91) | migrador — M02 |
| M03 | Coberto, com a política do `int.tryParse` do v0 (12 casos + BLOB) | migrador — orçamento legado |
| M04 | Coberto (reabertura sem callback, nada muda) | migrador — M04; protocolo — banco novo |
| M05 | Coberto | migrador — banco novo; protocolo — banco novo |
| M06 / M07 | Coberto: **recusa** (`classeInesperada` no migrador; bloqueio no protocolo) | migrador; protocolo — tabela de decisão |
| M08 | Coberto: falha injetada depois de cada um dos 16 passos da migração e dos 9 da criação, rollback integral conferido por snapshot bruto | migrador — M08 |
| M09 | **Parcial:** interrupção antes e depois do commit simulada pelo estado (marcador `emAndamento` + banco intacto ou já v1). Encerramento real do processo fica para a validação Android (Bloco D) | protocolo — reabertura após interrupção |
| M10 | Parcial: chaves por edição no banco (mesmo id em duas edições). O filtro do store é do Bloco C | migrador — dados por edição |
| M11 / M12 / M14 | Pendente (Bloco C: store por edição e coordenação única) | — |
| M13 | Coberto (sem FK; expositor ausente continua) | migrador — M13 |
| M15 | Coberto: S0 divergente aborta; backup de outra origem bloqueia; pré-validação falha sem gerar backup | migrador; protocolo |
| N01–N05 | Coberto (gatilhos, CHECK, NUL, afinidade, sequência) | migrador — N01–N05 |
| N06 / N07 | Coberto (11 casos de dado incompatível, recusa integral) | migrador — recusa de dados incompatíveis |
| N08 / N09 | Coberto (9 divergências, inclusive gatilho recriado depois de linha inválida) | migrador — classificação final |
| N12 | Coberto, **com a decisão de 2026-11-02:** marcador inválido **bloqueia** (não é mais reconstituído); ausente com v1 válido é reconstituído; falha ao gravar `pronto` não libera | protocolo; `user_database_marker_test.dart` |
| N13 / N14 | Coberto | protocolo — tabela; migrador — N14 |
| N16 | Sondas: N16 desktop 12/12 + P00; H8 Android P04–P12 aprovadas, P01–P03 inconclusivas (fila nativa do sqflite) | relatórios no scratchpad da sessão |

A política de tentativas entre inicializações está implementada como
**proposta** (`V1AttemptPolicy`) e aguarda aprovação.

## F5.3.2C — Bloco C: store por edição e coordenador único (2026-11-03)

Integração **preparada e desligada**: o `main.dart` continua com
`MinhaFeiraStore()` (fluxo legado v0). O fluxo v1 só existe pelo construtor
explícito `MinhaFeiraStore.v1(editionId: …, openPrepared: …)` e pelo
`UserDatabaseCoordinator`, e `user_database_v1_activation_test.dart` falha se
algum código fora de `lib/data/user/` passar a usá-los.

| ID | Situação | Teste |
|---|---|---|
| M10 | Coberto: favoritos, visitas, gastos e orçamento de 2026 não aparecem em 2027, com os mesmos idLocal | `minha_feira_store_v1_test.dart` — M10 |
| M11 | Coberto: remover gasto de outra edição não remove nada; `MAX(ordem)` e reordenação por edição | store v1 — M11 |
| M12 | Coberto: voz global entre edições | store v1 — M12 |
| M14 | Coberto: escrita durante a preparação espera e grava; fechamento durante a preparação não publica nada, a escrita falha e a conexão entregue tarde é fechada | store v1 — M14 |
| Concorrência | Coberto: nenhuma conexão simultânea ao banco do visitante durante a preparação (criação e migração); `Future` compartilhado (uma preparação para chamadas concorrentes); um consumidor por vez | store v1 — coordenador único |
| Falha sem perda | Coberto: falha na migração deixa o store indisponível, as escritas falham e o banco fica byte a byte igual | store v1 — falha de migração |

**Política de tentativas aprovada (2026-11-03):** uma tentativa automática
por inicialização; transitória repete no boot seguinte; três interrupções
seguidas exigem ação manual; estrutural não repete com o mesmo migrador.
Contador de interrupções persistente no marcador: incrementa quando uma
tentativa começa sobre um `emAndamento`; zera quando uma tentativa registra
resultado ou conclui; a ação manual não o zera. A ação manual não ignora
marcador inválido, classe do banco, pré-validação, S0 do backup nem
conferências (protocolo — "a ação manual não ignora nenhuma verificação").

**Journal PERSIST:** o pré-cheque do backup aceita `-journal` vazio ou com
os 28 bytes do cabeçalho zerados (estado do modo PERSIST depois de commit ou
rollback) e recusa qualquer cabeçalho não zerado como possível hot journal,
sem apagar nada. A conferência é refeita depois da captura.
`user_database_backup_test.dart` — "journal PERSIST" e pré-verificação.

## F5.3.2C — Bloco D: journal, recuperação e Android (2026-11-03)

| ID | Situação | Evidência |
|---|---|---|
| M09 | **Coberto no Android** com encerramento real do processo de sondas em 5 pontos (transação, antes do commit, depois do commit, durante o backup e durante a escrita com hot journal): sem perda nem duplicação; política de tentativas conferida no marcador | relatórios `m09_*` da sessão; `user_database_recovery_test.dart` (desktop) |
| Journal | Residual (magic zerado), ativo (magic presente), truncado e inválido classificados; backup aceita só ausente, vazio e residual | `user_database_recovery_test.dart`, `user_database_backup_test.dart` |
| Recuperação | Hot journal genuíno: a leitura somente leitura falha (`SQLITE_READONLY_ROLLBACK`); a recuperação devolve o último estado confirmado, com evidência e sem copiar o banco | recuperação (desktop) e `BKP_hot`/`M09_escrita` (Android) |
| N16 Android | P01a, P02 e P03 aprovadas; P01b registra que um `BEGIN` manual no callback é aceito no Android e bloqueia o banco | relatório `basicas` |

Pendente: API 24.

## F5.3.2C — Preparação da ativação (2026-11-03)

| Cenário | Situação | Teste |
|---|---|---|
| Ativação v0 → v1 com os mesmos dados | Demonstrada em pasta temporária | `user_database_v1_activation_test.dart` — ATIVAÇÃO |
| App antigo sobre v1 | Lê, não grava; banco segue v1 válido | idem — REVERSÃO |
| Limpeza de `tentativa_*` | Conservadora, 13 casos | `user_database_staging_cleanup_test.dart` |
| Situações do Minha Feira e "Tentar novamente" | Cobertas | `test/features/minha_feira/minha_feira_status_test.dart` |

P01b continua **reprovada** (divergência Android/desktop); ver `docs/F5.3.2C_ativacao_v1.md`.

## Auditoria Codex — 3 bloqueios corrigidos (2026-11-03)

| Bloqueio | Correção | Teste |
|---|---|---|
| 1 — nova tentativa inoperante | preparação em andamento separada da abertura; `Future` compartilhado; resultado anterior anulado | `minha_feira_store_v1_test.dart` — bloqueio 1 |
| 2 — limpeza sem validar o `.bak` local | par exato + `verifySeal` local; cópia de verificação por hash; auxiliar preserva | `user_database_staging_cleanup_test.dart` — bloqueio 2 |
| 3 — preservação antes da recuperação | exclusividade à parte; evidência integral (`.bin`); ensaio isolado pelo mesmo caminho; revalidação | `user_database_recovery_test.dart` — bloqueio 3 |
| P8 | original ausente ou recriado com backup: recusa controlada, nada restaurado | `user_database_v1_protocol_test.dart` — ensaios P8 |

Risco remanescente: o handler destrutivo do Android na abertura gravável (sem API no sqflite para trocá-lo); mitigado, não eliminado.
