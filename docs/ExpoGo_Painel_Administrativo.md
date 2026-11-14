# ExpoGo — Painel Administrativo

> Concluído em 2026-11-14 sobre o painel existente (F5.4 a F6.2 e
> ADR-F53-001): edições, revisões com cópia, plantas, estandes, grafo,
> alinhamento, chegadas, rotas, importação, pacote certificado, publicação
> e acesso dos expositores. Este documento descreve o que foi acrescentado
> e os fluxos completos. O aplicativo Flutter **não** foi alterado.

## 1. O que existe no painel

| Área | Onde | Situação |
|---|---|---|
| Edições: criar, renomear, estado, arquivar | `/admin/edicoes` | já existia |
| **Preparar nova edição** (duplicação seletiva) | `/admin/edicoes/{id}/duplicar` | **novo** |
| **Edição padrão do aplicativo** (troca explícita e reversível) | detalhe da edição, cartão "No aplicativo" | **novo** |
| Revisão nova a partir da publicada | detalhe da edição | já existia |
| **Diferenças da revisão** (prévia, com destaque na planta) | `/revisoes/{id}/diferencas` | **novo** |
| Plantas, estandes, posições, chegadas, grafo, alinhamento, rotas | menu "Mapa" e "Feira" | já existia |
| **Sugestões de posição** com evidência | `/revisoes/{id}/sugestoes-posicoes` | **novo** |
| Importação de expositores e estandes (CSV/XLSX) | `/revisoes/{id}/expositores/importar` | já existia |
| **Sugestões de correspondência na importação**, com confiança | prévia da importação | **novo** |
| Pendências que impedem a publicação | detalhe da edição e pacote | já existia |
| Exportar, certificar e publicar | `/revisoes/{id}/pacote` | já existia |
| **Restaurar revisão anterior** | tabela de revisões | **novo** |
| Acesso dos expositores: habilitar, suspender, convite do responsável | `/admin/edicoes/{id}/acessos` | já existia (F6.2) |
| **Moderação do feed** | `/admin/moderacao` | **novo** |
| **Indicadores da edição** | `/admin/edicoes/{id}/painel` | **novo** |
| **Histórico** (trilha administrativa) | `/admin/edicoes/{id}/historico` | **novo** |
| **Catálogo para o aplicativo** | `GET /api/v1/edicoes` | **novo** |

## 2. Como preparar a ABCasa 2027 com a 2026 publicada

1. Abrir a ABCasa 2026 e clicar em **Preparar nova edição**.
2. Informar o nome ("ABCasa Fair 2027") e o identificador (`abcasa-2027`).
3. Escolher o que aproveitar:
   - plantas;
   - estandes, ou seja, códigos e rótulos;
   - expositores (o cadastro);
   - grafo e base espacial.

   Ficam **desmarcadas por padrão** as posições dos estandes e as
   associações expositor ↔ estande, porque podem ter mudado. Os acessos dos
   expositores (empresas habilitadas, vínculos e convites) **nunca** passam
   de uma edição para outra.
4. A 2027 nasce em rascunho, com dados próprios: linhas novas no banco. A
   2026 não é tocada e **continua publicada e padrão** do aplicativo.
5. Na 2027:
   - trocar a planta, se mudou;
   - importar a planilha de expositores e estandes. A prévia sugere
     correspondências por nome, com o nível de confiança: o mesmo cadastro
     com outro código, ou o código usado na 2026. Nada é aplicado sem
     aceite;
   - aplicar as **sugestões de posição** que tiverem evidência: mesmo
     código e mesma imagem de planta;
   - posicionar os demais estandes no editor;
   - definir os nós de chegada;
   - conferir as rotas.
6. Quando não houver pendências: **Pacote** → exportar e certificar →
   publicar. A 2027 entra no catálogo do aplicativo ao lado da 2026.
7. Quando for a hora, abrir a 2027 e **Definir como edição padrão**. A
   troca é registrada no histórico; para voltar, basta definir a 2026 como
   padrão de novo. Nenhuma das duas é apagada.

## 3. Como atualizar uma edição já publicada

Por exemplo, um expositor mudou de estande na ABCasa 2026, ou um corredor
foi alterado.

1. Na edição, **Criar a revisão N+1**. Ela parte da publicada, que **não
   muda** e continua no aplicativo.
2. Fazer as alterações na revisão nova:
   - cadastro, estandes, posições e chegadas pelo painel;
   - corredores: o grafo é uma cópia somente leitura no painel, então a
     alteração do grafo segue o fluxo da base espacial (campanha e pacote
     de origem registrado pela linha de comando).
3. Abrir **Diferenças da revisão**: estandes, expositores, pontos de
   interesse, nós, corredores e acessos adicionados, removidos ou
   alterados, com as posições marcadas na planta.
4. Resolver as pendências listadas.
5. Ir em **Pacote** e exportar. A certificação usa o mesmo validador do
   app.
6. Publicar. A anterior passa a "substituída" na mesma transação; o
   pacote dela continua baixável por hash.

## 4. Como restaurar uma revisão

Na tabela de revisões, **Restaurar** numa revisão substituída. É criada
uma revisão **nova** (N+1) com os dados e a base espacial da escolhida, e
ela passa pelo mesmo fluxo de diferenças, exportação, certificação e
publicação.

A revisão antiga não é reativada, por dois motivos:
- o aplicativo só aceita `packageVersion` crescente;
- reativar apagaria a ordem do histórico.

Nada é apagado.

## 5. Publicação e integridade

- **Revisões imutáveis:** a revisão publicada ou substituída e o pacote
  certificado nunca são alterados; as rotas de edição recusam revisão que
  não esteja em preparação.
- **Publicação:**
  - trava a edição;
  - remonta o pacote e confere com o exportado;
  - troca a publicada na mesma transação (já existia).
- **Edição padrão:**
  - trava as edições envolvidas (`FOR UPDATE`, em ordem de id);
  - um índice único parcial garante uma só padrão;
  - só uma edição não arquivada com revisão publicada pode ser a padrão.
- **Trilha:** toda operação relevante grava `admin_audit_events` na mesma
  transação. Isso vale para criação e duplicação de edição, criação,
  restauração e publicação de revisão, edição padrão, sugestões de posição
  aplicadas e moderação.

## 6. Contrato de atualização dos dados do aplicativo

O aplicativo atualiza plantas, estandes, expositores e rotas **sem novo
APK**:

1. `GET /api/v1/edicoes` devolve o catálogo:
   - `padrao`: o `editionId` da edição padrão, ou `null`;
   - `edicoes[]`: para cada edição, `editionId`, `nome`, `padrao`,
     `packageVersion` (revisão ativa), `packageHash` (SHA-256 do manifesto
     certificado), `publicadaEm`, `manifesto` (URL por hash) e `publicada`
     (URL do inventário).

   Só aparecem edições não arquivadas com revisão publicada.
2. O app escolhe a edição: a padrão, ou a que o usuário escolher. Se o
   `packageHash` for diferente do ativo local e o `packageVersion` for
   maior, há atualização.
3. `GET /api/v1/edicoes/{editionId}/publicada` devolve o inventário
   (caminho, bytes e SHA-256 de cada arquivo). Os arquivos vêm de
   `GET /api/v1/pacotes/{hash}/{caminho}`, que são imutáveis.
4. O app baixa tudo para uma área temporária e confere tamanho e SHA-256
   de cada arquivo, além do manifesto. Só com o pacote completo e válido
   o deixa pendente.
5. A ativação acontece **só na inicialização segura e sem rota ativa**. A
   última versão válida continua para uso offline, e uma navegação em
   andamento nunca troca de grafo ou revisão.

A parte de um único `editionId` (passos 3 a 5) já existe no app
(`PackageUpdater`, `PackageStore`, Fase 8 do ADR-F53-001). **Depende do
Flutter:** consultar o catálogo, escolher a edição padrão e trocar de
edição. A troca de edição muda o banco do visitante, que é separado por
edição (ADR-F53-001), e deve seguir a mesma ativação segura.

## 7. Moderação do feed

`/admin/moderacao` lista as publicações, com filtros por edição, empresa,
situação e moderação, além de busca. O detalhe mostra o conteúdo, as
imagens, o autor e os históricos.

- **Retirar:** exige justificativa. A publicação sai do feed, fica
  "retirada" e **moderada**. A empresa vê o aviso, com o motivo, e não
  consegue publicá-la de novo.
- **Liberar:** só o administrador, também com justificativa. A publicação
  continua retirada até a empresa publicar de novo.
- Cada ação fica em `publication_moderations` e na trilha, com o
  administrador.

## 8. Indicadores da edição

Filtro por edição e por período: 7, 30 ou 90 dias, desde a criação, ou
datas personalizadas, no horário de Brasília. Os indicadores são:
- expositores cadastrados;
- empresas habilitadas;
- estandes associados;
- pendências e revisões;
- publicações no ar e moderadas;
- curtidas e comentários;
- rotas solicitadas, navegações iniciadas e chegadas confirmadas;
- taxa de conclusão por jornada, com amostra mínima de 5;
- gráficos diários;
- empresas mais procuradas.

Tudo vem de registros reais, com os contratos de métricas autenticadas e
de jornada. A chegada confirmada **não** é comprovação de visita física.
Até o app enviar os eventos, os números de navegação ficam em zero.

## 9. Limitações reais

- **Grafo:** o painel não edita o grafo; ele é uma cópia somente leitura.
  Corredores e nós mudam pelo fluxo da base espacial (pacote de origem
  registrado pela linha de comando), e a diferença aparece na prévia.
- **Sugestões de posição:** só com a mesma imagem de planta. Planta nova
  exige posicionamento manual; não há visão computacional.
- **Importação:** as sugestões se baseiam na semelhança de nomes, sem
  normalização semântica. Nomes muito diferentes da mesma empresa não são
  detectados.
- **App:** o catálogo e a edição padrão ainda não são consumidos pelo app.
- **PostgreSQL:** os testes de concorrência deste módulo não foram
  executados sem o banco de teste descartável.
