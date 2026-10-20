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
