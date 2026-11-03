# ExpoGo — F6.2: habilitação e gestão de acesso dos expositores

> Fase dividida em etapas pequenas e auditáveis (E1 a E5). Este documento
> registra as decisões aprovadas e o que cada etapa entregou. Base: a
> fundação de identidade da F6.1 (`docs/ExpoGo_F61_Identidade.md`), cujos
> serviços são reaproveitados, sem duplicar regras.

## 1. Decisões aprovadas

| | Decisão |
|---|---|
| D1 | Convite: link manual temporário na E2; SMTP real antes da produção. |
| D2 | Histórico administrativo persistente dos espaços. |
| D3 | No máximo um convite de acesso principal pendente por espaço. |
| D4 | Associação espaço ↔ cadastro editável, com restrições de integridade. |
| D5 | Ações sobre o espaço em edições em rascunho, em teste e publicadas; edição arquivada é só leitura. |
| D6 | Login no portal considera o estado ativo dos espaços. |
| D7 | E-mail integral visível ao administrador global. |
| D8 | Equipe do expositor visível só para consulta no painel global. |

## 2. E1: serviços administrativos, integridade e segurança

Só serviços (e a linha de comando, que os usa). Sem telas nem rotas novas;
nada foi exposto na API pública.

### 2.1 Histórico administrativo (D2)

- **Tabela e migração:** tabela nova `exhibitor_space_events`, criada pela
  migração `0011_historico_espacos`. A migração só acrescenta, e o
  `downgrade` remove só essa tabela.
- **Campos:**
  - espaço, tipo, administrador (obrigatório) e data;
  - revisão, cadastro (id, nome e código), convite, vínculo e e-mail,
    conforme a ação.
- **Tipos:** `criado`, `associado`, `desassociado`, `habilitado`,
  `suspenso`, `reabilitado`, `convite_emitido`, `convite_reemitido`,
  `convite_revogado`, `acesso_revogado`.
- **Gravação:** sempre na mesma transação da ação. Uma ação recusada ou
  desfeita não deixa evento.
- **Nunca registra** tokens, hashes ou senhas.
- **Cadastro sem chave estrangeira:** o cadastro do expositor é guardado
  por id, nome e código, sem chave estrangeira. Um cadastro desassociado
  pode ser removido depois, e o histórico continua legível.
- **Ações sem mudança não registram:** habilitar um espaço já ativo ou
  suspender um já suspenso não muda nada (o serviço devolve `False`).
- **Autoria na linha de comando:** todo comando exige `--admin` (um
  administrador ativo). Não há evento sem autor.
- **Cópias de revisão:** as associações copiadas automaticamente junto com
  uma revisão (F6.1) não geram evento, porque não são uma ação do
  administrador. Ficam rastreáveis pelo `copied_from_id`.

### 2.2 Convite de acesso principal único (D3)

- **Emissão** (`invite_owner`), em ordem:
  1. trava o espaço;
  2. trava o vínculo do destinatário (se existir);
  3. revoga **todos** os convites de acesso principal pendentes do espaço,
     de qualquer e-mail;
  4. confere, já com o estado confirmado, que não há acesso principal ativo;
  5. cria o convite novo.
- **Histórico:** reemissão (`convite_reemitido`) quando havia um pendente;
  senão, `convite_emitido`.
- **Dois administradores ao mesmo tempo:** ficam em série na trava do
  espaço, e no fim há um só convite pendente.
- **Aceite simultâneo à emissão:**
  - o aceite vem antes: a emissão vê o acesso principal e é recusada
    (`owner_exists`);
  - o aceite vem depois: encontra o convite já revogado
    (`invalid_invitation`);
  - nunca termina com acesso ativo e convite pendente, nem com dois
    responsáveis.
- **Convites de funcionário:** não são tocados, a não ser o do próprio
  e-mail convidado para acesso principal (a decisão mais recente sobre a
  pessoa prevalece, regra da F6.1).
- **Convite revogado ou expirado:** não é aceito (regras da F6.1).

### 2.3 Revogação de convite pelo administrador

`revoke_owner_invitation(space, invitation_id, admin)`, só por serviço e
pela linha de comando, nunca pela API pública:

| Situação do convite | Resultado |
|---|---|
| Pendente (mesmo expirado) | Revogado, com evento `convite_revogado` |
| Já revogado | Nada muda e nada é registrado (idempotente, devolve `False`) |
| Já aceito | 409 `invitation_closed` (para tirar o acesso, revogue o acesso principal) |
| De outro espaço, de funcionário ou inexistente | 404 |

- **Revogação simultânea a um aceite:** o consumo condicional decide: ou o
  aceite vence (409) ou encontra o convite revogado.

### 2.4 Associação e desassociação (D4)

- **Estados que existem no modelo atual** (nenhum foi criado):
  - edição: `rascunho`, `em_teste`, `publicada`, `arquivada`;
  - revisão: `rascunho`, `publicada`, `substituida`. Os dois últimos
    existem, mas nenhum código os atribui ainda.

  A regra de edição de dados de revisão já existente é
  `revision_data.is_editable`: revisão em rascunho, de edição em rascunho
  ou em teste.
- **Associar** (`link_exhibitor`) e **desassociar** (`unlink_exhibitor`)
  exigem:
  - revisão editável;
  - a mesma edição;
  - edição não arquivada.
- **Um cadastro, um espaço:** um cadastro pertence a no máximo um espaço,
  e um espaço tem uma associação por revisão.
- **Sem semelhança de nome:** nada é associado por semelhança. O cadastro
  é sempre indicado, e `unlinked_exhibitors` lista os candidatos livres.
- **O que a desassociação preserva:** o espaço, os vínculos, os convites e
  o cadastro. Ela só remove a associação daquela revisão e registra
  `desassociado` com o nome e o código do cadastro.
- **Associação já copiada:** se ela já foi copiada para outra revisão
  (`copied_from_id`), a desassociação é recusada (`link_copied`). Apagar a
  associação quebraria a referência da cópia (perda de rastreabilidade).
- **Edição publicada:** as associações não mudam (a revisão não é
  editável); só as ações sobre o espaço (D5).

### 2.5 Remoção de cadastro associado

- **Antes:** `remove_exhibitor` apagava o cadastro sem olhar as
  associações, e a chave estrangeira fazia o painel responder **500**.
- **Agora:** a remoção é recusada com erro de domínio
  (`RevisionDataError`: "Este expositor está associado ao espaço de acesso
  de um expositor..."). O painel redireciona com a mensagem, e o cadastro e
  a associação ficam como estão.

### 2.6 Consultas administrativas (`app/space_overview.py`)

- **`list_spaces(edition)`:** nome, situação, cadastro associado na revisão
  mais recente, e-mail do acesso principal, convite pendente (e-mail,
  validade, se expirou) e tamanho da equipe.
- **`space_detail(edition, public_id)`:**
  - o resumo;
  - associações por revisão (e se foram copiadas);
  - equipe (nome, e-mail, papel, situação, permissões), só para consulta;
  - histórico com o e-mail do administrador.
- **`space_in_edition` e `unlinked_exhibitors`.**
- **Isolamento:** um espaço de outra edição dá 404.
- **Nunca saem daqui** tokens, hashes ou senhas.

### 2.7 Login no portal (D6)

- **Regra:** a conta precisa ser o acesso principal ativo de **algum
  espaço ativo**. Um espaço suspenso ou pendente não conta, mas também não
  impede o acesso pelos outros espaços ativos da conta.
- **Por espaço:** cada operação continua conferida espaço a espaço
  (`app/authz.py`). Um espaço suspenso responde `space_unavailable` mesmo
  com sessão de portal válida.
- **Funcionários:** continuam fora do portal (decisão da F6.1). A regra
  considera só o vínculo de responsável, sem ampliar privilégios.
- **Sessão pessoal:** a sessão do app não é afetada.

### 2.8 Ordem das travas (acréscimo ao mapa da F6.1)

O espaço passa a ser a **primeira** trava das ações do administrador:

| Caminho | Ordem |
|---|---|
| Habilitar, suspender, reabilitar | espaço → histórico |
| Associar, desassociar | espaço → associação → histórico |
| Emitir convite de acesso principal | espaço → vínculo do destinatário → convites → histórico |
| Revogar convite (administrador) | espaço → convite → histórico |
| Revogar acesso principal | espaço → vínculo → convites → histórico → conta → sessões de portal |

- **Sem ciclo novo:** nenhum caminho trava o espaço depois de um vínculo,
  um convite ou uma conta. O aceite de convite não trava o espaço, só o lê.
- **Mesma forma de trava:** `FOR NO KEY UPDATE`, compatível com as chaves
  estrangeiras que apontam para o espaço.

### 2.9 Linha de comando

- **Mesmos serviços:** os comandos usam os mesmos serviços e regras que o
  painel usará.
- **Comandos novos:** `space-unlink --space --revision --admin`,
  `space-revoke-invite --space --invitation --admin` e
  `space-show --edition --space` (detalhe e histórico).
- **Comandos alterados:**
  - `space-list` mostra o acesso principal e o convite pendente;
  - `space-enable` e `space-suspend` avisam quando nada mudou.
- **Mudanças de comportamento:**
  - `space-link` passa a exigir revisão editável;
  - todos os comandos de espaço recusam edição arquivada.

### 2.10 Testes e resultados

- **`tests/test_space_admin.py`** (23):
  - histórico de cada ação com o administrador;
  - sem tokens no histórico;
  - ação recusada não deixa histórico;
  - habilitar ou suspender sem mudança não registra;
  - convite principal único;
  - reemitido, revogado e expirado não são aceitos;
  - convites de funcionário intactos;
  - convite com acesso ativo recusado;
  - revogação pelo administrador (idempotente; já aceito explícito; outro
    espaço ou funcionário dá 404);
  - desassociar e associar outro cadastro;
  - mesma edição e cadastro livre;
  - revisão não editável bloqueia a associação;
  - edição arquivada é só leitura;
  - associação copiada não é desfeita;
  - remoção de cadastro associado recusada, inclusive pelo painel (ciclo
    HTTP real, sem 500);
  - consultas isoladas por edição e sem token;
  - cadastros livres;
  - login no portal com espaço suspenso, com vários espaços e para
    funcionário.
- **`tests/test_space_admin_concurrency.py`** (3, PostgreSQL, 10 rodadas
  cada):
  - quatro administradores emitindo ao mesmo tempo: um só convite
    pendente, e todas as emissões registradas;
  - emissão × aceite;
  - revogação × aceite, com o estado final conferido.
- **`tests/test_identity_cli.py`** (+2) e **`tests/test_identity_migration.py`**
  (+1, `0011` com `upgrade` e `downgrade`).
- **Ajustado:**
  `tests/test_identity_concurrency.py::test_dois_acessos_principais_simultaneos`.
  Com a D3, dois convites de acesso principal pendentes não se alcançam
  mais pelos serviços. Os dois convites passaram a ser montados direto no
  banco, para continuar provando o índice parcial de um responsável ativo.
- **Resultados:**
  - PostgreSQL descartável: **401 aprovados, 8 pulados, 0 falhas**, nenhum
    deadlock no log durante a suíte;
  - SQLite: **386 aprovados, 23 pulados, 0 falhas**;
  - migrações aprovadas nos dois.

### 2.12 Revisão da E1 (antes do commit)

Uma revisão técnica (Claude Opus, sem independência, porque é o
implementador; pendente de auditoria retroativa do Codex) apontou dois
achados médios e quatro baixos. Todos foram tratados.

- **M1: edição arquivada só leitura também para o expositor.**
  - **Aceite de convite:** recusado (409 `edition_archived`); o convite não
    é consumido.
  - **Gestão da equipe pelo portal:** convidar, alterar permissões,
    suspender, reativar, revogar e revogar convite pendente são recusados.
    Rotas novas com `writable=True` (`TeamWriter`); as consultas (`GET`)
    continuam. O serviço também recusa (`_require_team_manager`).
  - **Trava compartilhada da edição:** `_require_open_edition` lê o estado
    com `FOR SHARE` na edição, então um arquivamento simultâneo espera a
    operação ou é visto por ela. A edição é travada depois do espaço (ações
    do administrador) e antes de vínculos e convites (ações do expositor);
    o arquivamento só trava a edição.
  - **Nada é apagado:** vínculos, convites e histórico ficam como estão.
    Outras edições não são afetadas.
- **M2: autoria na linha de comando.** Todo comando que altera dados pede a
  senha do administrador de `--admin` no terminal, sem eco (nunca em
  argumento), e a confere com o mesmo `admins.authenticate` e o mesmo
  limite de tentativas (`login_attempts`) do login do painel.
  - Sem a senha certa, nada é feito e nada é registrado.
  - As consultas (`space-list`, `space-show`) não pedem senha, como antes.
  - Não foi preciso decisão arquitetural nova: só mecanismos existentes.
- **B1: conflitos concorrentes viram erro de domínio.**
  - Associar trava o cadastro (espaço → cadastro), e remover o cadastro
    também o trava antes de conferir a associação. Duas associações do
    mesmo cadastro, ou associação × remoção, ficam em série.
  - Como última defesa, a violação das restrições do banco é traduzida
    (`exhibitor_already_linked`, `space_already_linked`,
    `exhibitor_missing`, ou a mensagem de cadastro associado), com a
    transação desfeita.
  - A CLI recebe esses erros como erro de domínio, sem traceback.
- **B2: desassociação × cópia de revisão.**
  - A associação a desfazer é travada com `FOR UPDATE`, então uma cópia que
    passasse a apontar para ela espera.
  - Uma violação de chave estrangeira restante vira `link_copied`.
  - Hoje a cópia só acontece entre edições diferentes, então esse caso não
    é alcançável pelos serviços; fica só documentado e protegido.
- **B3: sessões de portal sem espaço ativo.**
  - Revogar o acesso principal ou **suspender o espaço** encerra as
    sessões de portal da conta se ela não for mais o acesso principal de
    nenhum espaço ativo (a mesma regra do login, D6). Os outros espaços
    ativos e as sessões pessoais do app não são afetados.
  - Um teste da F6.1 passou a esperar 401 (sessão de portal encerrada) em
    vez de 403 para o responsável cujo único espaço foi suspenso. O
    funcionário continua recebendo 403 `space_unavailable`.
- **B4: convite de acesso principal × convite de funcionário.**
  Comportamento documentado e coberto por teste: convidar para acesso
  principal um e-mail com convite de funcionário pendente no mesmo espaço
  fecha esse convite (a decisão mais recente sobre a pessoa prevalece). Os
  convites de outras pessoas ficam.

**Ordem das travas, atualizada:** espaço → edição (compartilhada) →
cadastro → vínculo → convites → histórico → conta → sessões. O arquivamento
trava só a edição; o aceite e a gestão da equipe travam a edição
(compartilhada) antes do vínculo.

**Testes adicionados:**

- `test_space_admin.py` (+7):
  - M1: aceite, gestão da equipe e consulta; serviços; outra edição não é
    afetada;
  - B3: revogação com o outro espaço suspenso; suspensão com outro espaço
    ativo;
  - B4.
- `test_space_admin_concurrency.py` (+3, PostgreSQL, 10 rodadas):
  - mesmo cadastro em dois espaços ao mesmo tempo;
  - remoção × associação;
  - arquivamento × aceite.
- `test_identity_cli.py` (+3): senha errada (nada feito, falha contada,
  senha fora da saída); bloqueio após tentativas; consultas sem senha.

**Resultados:**

- PostgreSQL descartável: **411 aprovados, 11 pulados, 0 falhas**, nenhum
  deadlock no log;
- SQLite: **396 aprovados, 26 pulados, 0 falhas**.

### 2.11 Limitações e pendências para E2 a E5

- **E2:** a entrega do convite pelo link manual (D1). Até lá, sem provedor
  de e-mail, emitir convite responde 503 em produção, como na F6.1.
- **E3 e E4:** telas de consulta e de ações no painel, sobre estes
  serviços.
- **Edição publicada:** as associações só mudam numa revisão nova
  (recurso ainda inexistente).
- **Sessões de portal:** corrigido na revisão (§2.12, B3). Revogar o acesso
  principal ou suspender o espaço encerra as sessões de portal sem nenhum
  espaço ativo.
- **Autoria na linha de comando:** autenticada por senha (§2.12, M2). Quem
  roda a linha de comando ainda precisa das credenciais do banco; a senha
  confere a identidade do administrador registrado no histórico.
- **Auditoria retroativa do Codex:** a E1 (incluindo esta revisão) está
  pendente de auditoria retroativa do Codex.

## 3. E2: entrega manual segura do convite de acesso principal

> **Situação de auditoria:** a E1 (com a revisão da §2.12) e a E2 estão
> **pendentes de auditoria retroativa independente do Codex**.

### 3.1 Decisões aprovadas

| | Decisão |
|---|---|
| D-A | SMTP real antes de disponibilizar o fluxo aos expositores. Nesta E2, só contas verificadas em ambiente de teste. Nenhum comando de verificação manual de usuários. |
| D-B | Canal de entrega (`manual` ou `email`) no histórico, migração `0012`. |
| D-C | Sempre o código do convite; o link (token no fragmento) só com a URL base configurada. Não se presume que a página de aceite exista. |
| D-D | Sem entrega manual de convites de funcionário. |
| D-E | Fluxo manual só na linha de comando; a interface fica para a E4. |

### 3.2 O que foi implementado

- **`ManualDelivery`** (`app/mailer.py`): segue o protocolo `Mailer` e
  serve a **uma** operação.
  - Não envia nada: guarda a mensagem só em memória.
  - Aceita uma única mensagem, e só o convite de **acesso principal**.
    Convite de funcionário, verificação, recuperação e qualquer outra
    mensagem falham, como sem provedor.
  - `take()` entrega a mensagem uma vez.
  - Cada carteiro declara o seu canal (`DeliveryChannel`: `email` ou
    `manual`).
- **`space-invite-owner --manual`** (`app/cli.py`): exige a senha do
  administrador (M2). Mostra **uma vez** que o convite foi **gerado** e
  **não enviado**, a validade, a regra de uso único (só a conta verificada
  com aquele e-mail aceita), o código e, com a URL base, o link
  `<base>/convite#t=<token>`. Avisa que o código não será mostrado de novo
  e que, se ele se perder, é preciso emitir outro.
- **Mensagens verdadeiras:**
  - sem `--manual` e sem provedor: o comando falha, sem gerar convite;
  - com provedor: "gerado e enviado por e-mail" (o "enviado" só quando há
    envio);
  - em todos os comandos, a saída só é impressa **depois** da confirmação
    da transação. Uma operação desfeita não mostra código nem anuncia
    sucesso.
- **Histórico:** `exhibitor_space_events.delivery` (migração
  `0012_canal_do_convite`, que só acrescenta a coluna) guarda o canal nos
  eventos de emissão e reemissão. O token nunca entra no histórico.
- **URL base opcional:** `EXPOGO_INVITE_BASE_URL` (`app/config.py`).
  - Precisa ser `https`, ou `http` só em `localhost`, sem consulta nem
    fragmento; senão, a configuração é recusada.
  - O token vai no **fragmento**, que o navegador não envia ao servidor:
    não aparece em logs de acesso nem no `Referer`.

### 3.3 Onde o token aparece (e onde não)

| Lugar | Token |
|---|---|
| Saída da linha de comando, na execução que emitiu | Sim, uma vez |
| Banco (`exhibitor_invitations`) | Não, só o SHA-256 |
| Histórico, `space-show`, `space-list`, consultas | Não |
| Logs do backend | Não (o backend não registra tokens) |
| Cookies, mensagens flash, URLs de consulta | Não (nada disso é usado na E2) |
| Respostas posteriores | Não; para outro código, reemite-se (o anterior deixa de valer) |

Regras mantidas da F6.1 e da E1:

- validade de 7 dias e uso único;
- aceite só pela conta **verificada** com o e-mail do convite;
- um convite pendente por espaço (D3), com a reemissão revogando o
  anterior;
- revogação pelo administrador;
- travas e concorrência.

**Para a E4 (não implementado):** quando o painel ganhar esta ação, o
código só pode aparecer na resposta do próprio `POST`, com
`Cache-Control: no-store`. Nunca em mensagem flash: o cookie de sessão do
painel é assinado, mas não cifrado.

### 3.4 Testes e resultados

- **`tests/test_invite_manual.py`** (17):
  - `ManualDelivery` entrega uma vez e só aceita o convite de acesso
    principal;
  - a linha de comando mostra o código uma vez e não diz "enviado";
  - o banco guarda só o hash, e o canal fica no histórico;
  - o token não aparece no histórico nem nas consultas;
  - link com URL base e token no fragmento; URL base inválida recusada, e
    `localhost` por `http` aceito;
  - sem canal, nada é gerado;
  - senha errada: nada é gerado nem mostrado;
  - o código não aparece se a confirmação falhar;
  - aceite pela conta certa e recusa da errada, com uso único;
  - reemissão, revogação e expiração;
  - canal `email` quando há provedor;
  - entrega manual recusada para convite de funcionário.
- **`tests/test_identity_migration.py`** (+1): `0012` com `upgrade` e
  `downgrade`, preservando os eventos.
- **Suítes completas:**
  - PostgreSQL descartável: **419 aprovados, 21 pulados, 0 falhas**,
    nenhum deadlock. Os testes da E2 pela linha de comando usam um banco
    SQLite próprio e ficam pulados no PostgreSQL; o aceite e a concorrência
    no PostgreSQL seguem cobertos pelos testes da E1;
  - SQLite: **414 aprovados, 26 pulados, 0 falhas**.

### 3.5 Limitações

- **Fluxo incompleto sem SMTP (D-A):** o responsável não consegue criar nem
  verificar a conta em produção (cadastro e verificação respondem 503). A
  entrega manual serve a ambientes de teste, com contas já verificadas.
- **O administrador vê o token.** Mitigação: o convite é preso ao e-mail
  verificado do destinatário, é de uso único e tem validade de 7 dias.
- **Saída da linha de comando:** o código aparece no terminal de quem
  emitiu. Ele não vai para o histórico do shell (que guarda comandos, não
  saídas), mas pode ficar no rolamento do terminal ou num arquivo, se a
  saída for redirecionada.

## 4. E3: telas administrativas de consulta

> **Situação de auditoria:** a E3, como a E1 e a E2, está **pendente de
> auditoria retroativa independente do Codex**.

### 4.1 Decisões aprovadas

| | Decisão |
|---|---|
| D1 | Item "Acesso dos expositores" no grupo "Feira" do menu; `GET /admin/edicoes/{edition_id}/acessos` e `GET /admin/edicoes/{edition_id}/acessos/{public_id}`. |
| D2 | Convites de acesso principal **e** de funcionários, só para consulta, sem tokens nem hashes. |
| D3 | `Cache-Control: no-store` nas duas páginas. |
| D4 | Sem paginação nesta etapa; volume e custo avaliados (§4.4). |
| D5 | Contador de cadastros da revisão atual ainda sem espaço, sem ação. |
| D6 | `list_spaces` reescrita com consultas agrupadas, com o mesmo contrato e a mesma semântica. |

### 4.2 O que foi implementado

- **Consultas** (`app/space_overview.py`):
  - **`list_spaces`** agrupada pela edição: espaços, associações da
    revisão atual, acessos principais, convites pendentes e tamanho das
    equipes, sem nada espaço a espaço. Um teste compara o resultado com o
    resumo feito espaço a espaço (a semântica da E1): idêntico;
  - **`access_overview`:** contadores da edição inteira (total, ativos,
    pendentes, suspensos, sem acesso principal, convites pendentes ainda
    válidos, cadastros sem espaço), mais a busca (nome do espaço ou do
    cadastro, código, e-mail do acesso principal ou do convite) e o filtro
    por situação, aplicados sobre o mesmo resultado;
  - **`menu_counts`:** total e ativos sem acesso principal, numa consulta
    agregada;
  - **`invitation_history`:** todos os convites do espaço por papel, com a
    situação (pendente, expirado, revogado, aceito) calculada na hora, sem
    gravar nada;
  - **`EventView.delivery`** (o canal da E2) e as datas do espaço em
    `SpaceDetail`, todos com valor padrão (o contrato anterior continua
    válido).
- **Rotas** (`app/web_spaces.py`): só `GET`, só administrador logado, 404
  para espaço de outra edição ou inexistente, `Cache-Control: no-store`.
- **Telas:**
  - `spaces_list.html`: indicadores; busca e filtro; tabela com situação,
    cadastro atual, acesso principal ("Sem acesso principal" em
    destaque), convite pendente com validade ou "Expirado", e equipe;
    estado vazio; aviso de edição arquivada;
  - `space_detail.html`: situação e datas; associações por revisão (com a
    origem: direta ou copiada); convites de acesso principal; equipe e
    convites de funcionários; histórico com data, ação, administrador e
    canal.
  - Nenhum formulário, nenhum botão de ação.
- **Menu:** item com a contagem de espaços e alerta quando há espaço ativo
  sem acesso principal. Ícone novo (`i-key`) e selos de situação no
  `admin.css`.

### 4.3 Segurança

- Só o administrador global logado (`Admin`); sem login, vai para o login.
- Isolamento: o espaço é buscado pelo `public_id` **e** pela edição da URL.
  De outra edição ou inexistente: 404.
- Nenhuma rota altera dados (`POST` responde 405).
- As consultas não carregam tokens nem hashes. O teste confere a ausência
  de todos os tokens, hashes e hashes recalculados no HTML.
- Nenhuma regra de autenticação, autorização, convite ou concorrência da E1
  e da E2 mudou.

### 4.4 Volume e custo (D4)

- **Consultas da lista** (medido no SQLite e no PostgreSQL): o serviço faz
  **8 consultas com 3 e com 52 espaços** (custo constante). A página de
  acessos custa **3 consultas a mais** que a visão geral da edição, nos
  dois casos.
- **Renderização:** uma linha de tabela por espaço, sem consultas por
  linha. Para a escala de centenas de expositores, o HTML continua da ordem
  de dezenas de kB. Não há risco concreto que exija paginação agora.
- **Achado preexistente, fora da E3:** o menu lateral do painel (F5.4)
  calcula as pendências de publicação em `editions.publication_issues`
  (`editions.py:155`, `[e for e in revision.exhibitors if not e.stands]`),
  que carrega os estandes **cadastro a cadastro**.
  - Medido: a visão geral da edição passa de 13 para 62 consultas com 1 e
    com 50 cadastros, e toda página com edição no contexto (inclusive a de
    acessos) carrega esse custo.
  - Com centenas de cadastros, são centenas de consultas por página.
  - **Solução proporcional proposta** (não implementada; precisa de
    autorização, por ser código da F5.4): carregar os estandes dos
    cadastros de uma vez (`selectinload`) nessa função, sem mudar o
    resultado.
  - **Atualização (2026-11-02):** corrigido depois do commit da E3, como
    correção separada da F5.4 (`editions.load_stand_links`; ver o
    `backend/README.md`, "Custo das pendências de publicação", e o log).

### 4.5 Testes e resultados

- **`tests/test_web_spaces.py`** (12, ciclo HTTP real do painel):
  - autenticação exigida e isolamento entre edições;
  - nenhuma rota de alteração nem formulário;
  - lista com contadores e estados;
  - busca e filtro, com contadores da edição inteira;
  - convite expirado (na lista e no contador);
  - detalhe com convites aceito, pendente, revogado e expirado, equipe e
    permissões, convites de funcionário, histórico com autor e canal
    (e-mail e entrega manual);
  - nenhum token ou hash no HTML;
  - edição arquivada visível só para leitura;
  - item do menu, com contagem e consulta única;
  - custo constante em consultas (3 e 52 espaços);
  - lista agrupada igual ao resumo espaço a espaço.
- **Suítes completas:**
  - PostgreSQL descartável: **431 aprovados, 21 pulados, 0 falhas**,
    nenhum deadlock;
  - SQLite: **426 aprovados, 26 pulados, 0 falhas**.
- **Regressão:** os testes existentes das telas do painel passaram.

### 4.6 Limitações

- As ações (criar, associar, habilitar, suspender, convidar) continuam só
  na linha de comando até a E4.
- O N+1 preexistente do menu (§4.4) afeta todas as páginas do painel com
  edição no contexto (corrigido depois, como correção separada da F5.4;
  ver a atualização em §4.4).
- Sem paginação: se uma edição chegar a milhares de espaços, a tabela
  inteira é renderizada (as consultas continuam constantes).

## 5. E4: ações administrativas no painel

> **Situação de auditoria:** a E4.1, como a E1, a E2, a E3 e a correção de
> desempenho da F5.4, está **pendente de auditoria retroativa
> independente do Codex**.

### 5.1 Decisões aprovadas (análise da E4)

| | Decisão |
|---|---|
| D1 | Convite: nonce de uso único contra o reenvio do POST, com proteção contra repetição concorrente (não só no cookie). **E4.3.** |
| D2 | No painel, só entrega manual, até existir SMTP. |
| D3 | Revogar o acesso principal pelo painel. **E4.3.** |
| D4 | Corrigir a concorrência entre a criação de espaço e o arquivamento da edição. |
| D5 | Criar o espaço com associação opcional, numa única transação. |
| D6 | Confirmação das ações sensíveis conferida no servidor. |
| D7 | Associações só na revisão mais recente, quando editável. |
| D8 | Formatação do convite manual compartilhada com a linha de comando, com a mesma saída. **E4.3.** |
| D9 | Um commit por subetapa, depois de revisão e autorização. |

Divisão: **E4.1** criação e associações; **E4.2** habilitar e suspender;
**E4.3** convites e revogação do acesso principal; **E4.4** concorrência,
regressão e documentação final.

### 5.2 E4.1: criação de espaços e associações

**Rotas** (`app/web_spaces.py`), todas `POST`, com administrador logado e
CSRF, pelos serviços da E1:

| Rota | Campos | Efeito |
|---|---|---|
| `/admin/edicoes/{edition_id}/acessos` | `display_name`, `exhibitor_id` (opcional) | cria o espaço (pendente) e, se escolhido, associa o cadastro na **mesma transação** |
| `.../acessos/{public_id}/associar` | `exhibitor_id` | associa um cadastro da revisão atual |
| `.../acessos/{public_id}/desassociar` | `revision_id`, `confirmar=sim` | desfaz a associação da revisão atual |

- **Isolamento:**
  - um espaço de outra edição dá 404;
  - o cadastro tem de ser da revisão mais recente desta edição; de outra
    revisão ou de outra edição, é recusado com mensagem;
  - na desassociação, a revisão informada tem de ser a mais recente (D7).
- **Regras da E1** (revisão editável, um cadastro por espaço, uma
  associação por revisão, associação já copiada): ficam nos serviços. O
  painel só traduz os erros em mensagens.
- **Confirmação (D6):** desfazer a associação exige `confirmar=sim`,
  conferido no servidor. Sem a confirmação, nada é gravado.
- **Telas:**
  - lista: card "Novo espaço", com nome e cadastro opcional (só cadastros
    sem espaço; o seletor só aparece se a revisão atual for editável);
  - detalhe: seletor "Associar" quando não há associação na revisão atual,
    e "Desfazer associação", com caixa de confirmação, quando há;
  - edição arquivada: aviso de somente leitura, sem nenhum formulário;
  - revisão não editável: aviso de que as associações não podem mudar.

### 5.3 Transação, rollback e conflitos (`_attempt`)

Toda ação passa por `_attempt(request, db, operation, error_url=...)`:

1. Executa a operação e **confirma a transação** (`db.commit()`) **antes**
   de responder com o redirecionamento de sucesso.
2. Em **qualquer** erro, executa `db.rollback()` **antes** de responder.
   Nada feito pela metade é confirmado. Exemplo: criar o espaço e falhar
   ao associá-lo desfaz também a criação e o registro dela no histórico.
3. Voltam para a página com uma mensagem, sem gravar nada:
   - erro de domínio (`AccessError` da E1, com o texto dela);
   - violação de unicidade ou de chave estrangeira (conflito com outra
     operação);
   - conflito transacional do PostgreSQL: deadlock (`40P01`), serialização
     (`40001`) e trava indisponível (`55P03`), pela mesma função da API
     (`api_common._is_retryable`).
4. Continuam sendo erro (500), já desfeitos: outras violações de
   integridade (como `NOT NULL`), outros erros do banco e erros de
   programação. Nenhum erro inesperado é escondido.

**Por que é preciso:** a dependência `Db` do painel confirma a transação
quando a rota termina sem exceção. Se uma rota capturasse o erro e
redirecionasse sem desfazer, o que o serviço já tivesse feito seria
confirmado. Exemplo: o espaço criado antes de a associação falhar.

### 5.4 Criação × arquivamento (D4)

- **Problema:** `create_space` conferia o estado da edição no objeto em
  memória, sem trava. A chave estrangeira do espaço leva só `FOR KEY
  SHARE`, que não conflita com a gravação do estado da edição. Um
  arquivamento simultâneo podia deixar um espaço nascer numa edição já
  arquivada.
- **Correção** (`app/exhibitor_access.py`):
  - `create_space` agora trava a edição com `FOR SHARE` e relê o estado
    (`_lock_open_edition`), a mesma trava que `_require_open_edition` já
    usava nas demais ações;
  - o arquivamento grava a edição e por isso espera a criação; ou a
    criação espera o arquivamento e então relê a edição arquivada e é
    recusada.
- **Ordem das travas:**
  - criação: edição → espaço novo → cadastro;
  - as outras ações seguem a ordem global (espaço → edição → cadastro);
  - não há ciclo: ninguém mais vê o espaço novo antes do commit.
- **Testes determinísticos, nas duas ordens** (PostgreSQL): a primeira
  transação fica aberta, e o teste confirma em `pg_locks` que a segunda
  está esperando antes de liberar a primeira.
  - Criação antes: o arquivamento espera, e o espaço existe.
  - Arquivamento antes: a criação espera e é recusada
    (`edition_archived`), e nenhum espaço é criado.
  - Com o código anterior, os dois testes falham: nenhuma transação espera
    a outra.

### 5.5 Testes e resultados

- **`tests/test_web_space_actions.py`** (28 casos, SQLite e PostgreSQL):
  - login obrigatório;
  - CSRF ausente (422) e inválido (403), sem gravar;
  - criação pendente; nome obrigatório e limite de 150;
  - criação com associação e histórico (`criado` e `associado`);
  - falha na associação desfaz a criação: cadastro já associado, de outra
    edição, id inválido ou inexistente;
  - associação duplicada (espaço e cadastro);
  - cadastro de revisão anterior ou de outra edição;
  - revisão não editável;
  - desassociação: exige confirmação, só na revisão atual, associação
    copiada (pelo serviço);
  - isolamento entre edições;
  - edição arquivada: sem formulários, e as três rotas recusadas;
  - falha no commit: 500, nada gravado;
  - `40P01`, `40001` e `55P03` no commit: mensagem, nada gravado;
  - erro no meio da operação: deadlock, serialização e unicidade viram
    mensagem; `NOT NULL`, erro inesperado do banco e erro de programação
    dão 500; nos dois casos a criação é desfeita.
- **`tests/test_web_space_actions_concurrency.py`** (3, só PostgreSQL):
  - criação × arquivamento, nas duas ordens;
  - duas criações simultâneas pelo painel com o mesmo cadastro (5
    rodadas): um espaço criado, o outro pedido desfeito por inteiro, sem
    espaço órfão.
- **Verificação inversa:**
  - sem o `rollback` do erro de domínio, 6 testes de rollback falham;
  - com a `create_space` anterior, os 2 testes da D4 falham;
  - o código foi restaurado e conferido por hash.
- **E3:** o teste "sem rotas de alteração" virou "sem rotas de habilitar,
  suspender ou convidar" (E4.2 e E4.3).
- **Suítes completas:**
  - PostgreSQL descartável: **466 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **458 aprovados, 29 pulados, 0 falhas**.
- **Regressão:** as consultas da E3 (custo constante) e da F5.4 (N+1)
  continuam valendo.

### 5.6 Limitações e pendências

- Habilitar, suspender e convidar continuam na linha de comando até a E4.2
  e a E4.3.
- A lista de cadastros sem espaço vai inteira para o seletor. Para
  centenas de cadastros é adequado; não há busca no seletor.
- Sem a confirmação, a desassociação volta com mensagem. A caixa é
  obrigatória também no navegador (`required`), mas quem vale é o
  servidor.

### 5.7 E4.2: habilitar, reabilitar e suspender

> **Situação de auditoria:** a E4.2 está **pendente de auditoria
> retroativa independente do Codex**, como as etapas anteriores.

**Rotas** (`app/web_spaces.py`), `POST`, com administrador logado, CSRF e
isolamento por edição, pelos serviços `enable_space` e `suspend_space` da
E1 e pelo mesmo `_attempt` da E4.1 (commit antes do sucesso, rollback em
qualquer erro, conflitos como mensagem):

| Rota | Campos | Efeito |
|---|---|---|
| `.../acessos/{public_id}/habilitar` | — | pendente → ativo ("Espaço habilitado."); suspenso → ativo ("Espaço reabilitado."); já ativo: nada muda ("O espaço já estava ativo") |
| `.../acessos/{public_id}/suspender` | `confirmar=sim` | ativo ou pendente → suspenso; já suspenso: nada muda ("O espaço já estava suspenso") |

- **Mensagem de habilitar ou reabilitar:** vem do evento que o serviço
  registrou com o espaço já travado (`habilitado` ou `reabilitado`), e não
  do estado lido antes da trava.
- **Confirmação (D6):** a suspensão exige `confirmar=sim`, conferido no
  servidor. Sem ela, nada é gravado.
- **Tela:** no card "Situação" do detalhe:
  - "Suspender" para espaço ativo, com a caixa de confirmação;
  - "Habilitar" para espaço pendente;
  - "Reabilitar" para espaço suspenso;
  - edição arquivada: nenhum formulário.
- **Sessões (regra da E1, sem mudança):**
  - a suspensão encerra as sessões de **portal** do acesso principal que
    não tiver outro espaço ativo;
  - a sessão pessoal do app continua;
  - reabilitar não devolve as sessões encerradas, mas permite um novo
    login no portal;
  - se a confirmação da transação falhar, o encerramento das sessões
    também é desfeito.

**Testes:**
- **`tests/test_web_space_status.py`** (16 casos, SQLite e PostgreSQL):
  - habilitar pendente; reabilitar suspenso; suspender ativo;
  - operações repetidas, sem novo evento;
  - confirmação ausente ou diferente de `sim`;
  - CSRF ausente (422) e inválido (403);
  - sem login;
  - outra edição (404);
  - edição arquivada;
  - falha de commit: suspensão e encerramento de sessões desfeitos;
  - deadlock no commit vira mensagem;
  - sessões com um espaço (portal encerrado, app mantido) e com vários
    (portal mantido até o último espaço ativo ser suspenso).
- **Concorrência** (`tests/test_web_space_actions_concurrency.py`, só
  PostgreSQL):
  - suspensão × habilitação simultâneas, 10 rodadas: estado final sempre
    igual ao do último evento, sem erro;
  - suspensão × emissão de convite, 10 rodadas: ou o convite sai antes da
    suspensão, ou é recusado (`space_suspended`); nunca um convite emitido
    depois da suspensão.
- **Teste da E3** ajustado: agora só convidar e revogar o acesso principal
  continuam sem rota (E4.3).
- **Suítes completas:**
  - SQLite: **474 aprovados, 31 pulados, 0 falhas**;
  - PostgreSQL descartável: **483 aprovados, 21 pulados, 1 falha**. A
    falha é instável e preexistente, explicada abaixo.

**Achados preexistentes (fora da E4.2, não corrigidos):**

1. **Teste instável da E1**
   (`test_b1_remocao_concorrente_com_associacao`):
   - **Causa:** quando a remoção do cadastro confirma antes, o
     `session.get(Exhibitor, ...)` do próprio teste devolve `None`. O teste
     passa esse `None` para `link_exhibitor` (`AttributeError`), em vez de
     tratar como o resultado esperado (`exhibitor_missing`).
   - **Diagnóstico:** confirmado por traceback.
   - **Não é regressão:** reproduzido também no código anterior à E4.1
     (1 em 10 execuções). O produto não é afetado: no painel,
     `_current_exhibitor` recusa um cadastro inexistente antes de chamar o
     serviço.
   - **Correção proposta:** ajustar só o teste. Precisa de autorização.
2. **Janela entre suspensão e login no portal (F6.1/E1):**
   - **Causa:** `portal_login` (API) confere se há espaço ativo **antes**
     de travar a conta e só depois cria a sessão (`create_session`, que
     trava a conta). Se a suspensão rodar inteira entre esses dois passos,
     fica uma sessão de portal ativa com o único espaço suspenso.
   - **Diagnóstico:** reproduzido de forma determinística no PostgreSQL
     com uma sondagem temporária (removida).
   - **Impacto limitado:** toda operação do portal confere o espaço
     (`space_unavailable`), e nada do espaço suspenso fica acessível. Mas a
     regra "sem espaço ativo, sem sessão de portal" deixa de valer nessa
     janela.
   - **Correção proposta:** refazer a conferência depois de travar a
     conta, na mesma transação. É mudança na API e precisa de
     autorização.

### 5.8 Correções dos achados da E4.2 (sem commit)

> **Situação de auditoria:** as duas correções estão **pendentes de
> auditoria independente do Codex**.

1. **Login no portal × suspensão:** corrigido. A conferência do espaço
   ativo é feita com a conta travada (`create_session(require=...)`).
   Detalhes em `docs/ExpoGo_F61_Identidade.md` §14.
   - **Testes determinísticos no PostgreSQL**
     (`tests/test_portal_login_race.py`):
     - login × suspensão, nas duas ordens;
     - login × revogação do acesso principal, nas duas ordens;
     - vários espaços: com outro espaço ativo, a suspensão não encerra nem
       bloqueia o login; suspender o último espaço ativo volta a
       coordenar pela trava, nas duas ordens.
   - **Também no SQLite:**
     - falha de commit no login: nenhuma sessão criada, e a anterior
       preservada;
     - o login do app sem mudança.
   - **Verificação inversa:** com a conferência antes da trava, os 3
     testes da janela falham.
2. **Teste instável da E1** (`test_b1_remocao_concorrente_com_associacao`):
   corrigido só no teste.
   - Cada transação carrega o cadastro **antes** da largada, como o
     chamador real. Assim o serviço sempre recebe um objeto, e quando a
     remoção vence, quem detecta é o próprio serviço (`exhibitor_missing`).
   - Só dois desfechos são aceitos, cada um com o estado final conferido:
     - associação vence: remoção recusada, cadastro existe e associado;
     - remoção vence: `exhibitor_missing`, sem cadastro e sem associação.
   - Dois testes determinísticos novos cobrem cada desfecho com ordem
     forçada (`pg_locks`).
   - Resultado: 15 execuções seguidas aprovadas.

**Risco residual, não corrigido** (três operações simultâneas):
- **Causa:** o aceite do convite de acesso principal
  (`accept_invitation`) não trava o espaço.
- **Janela:** se o aceite e um login completo acontecerem dentro da
  janela de uma suspensão em andamento (depois de ela conferir que não há
  acesso principal e antes de confirmar), a sessão de portal pode
  sobreviver à suspensão.
- **Impacto limitado:** as operações do portal conferem cada espaço
  (`space_unavailable`).
- **Correção proposta:** o aceite travar o espaço (`FOR SHARE`, ordem
  espaço → edição → vínculo). Precisa de autorização.

### 5.9 Correção do risco residual: aceite × suspensão × login (sem commit)

> **Situação de auditoria:** **pendente de auditoria independente do
> Codex**.

O risco residual registrado em §5.8 foi corrigido: o aceite do convite
trava o espaço (`FOR SHARE`) e relê a situação dele. Detalhes em
`docs/ExpoGo_F61_Identidade.md` §15.

**Testes** (`tests/test_accept_suspend_race.py`):
- **Só no PostgreSQL, determinísticos** (espera conferida em `pg_locks`):
  - aceite antes da suspensão: a suspensão espera, o vínculo vale e o
    portal fica encerrado;
  - suspensão antes do aceite: o aceite espera e é recusado
    (`space_suspended`), sem consumir o convite, que volta a valer se o
    espaço for reabilitado;
  - aceite e login durante a suspensão (a janela original): os dois são
    recusados, e não sobra sessão nem vínculo;
  - com outro espaço ativo, nas duas ordens: a sessão de portal continua,
    só para o outro espaço;
  - reemissão aberta × aceite do código antigo: recusado
    (`invalid_invitation`), e o código novo vale.
- **Também no SQLite:**
  - convite revogado e expirado;
  - falha de commit no aceite (`XX000` → 500, `40P01` → 409): nada
    confirmado, e o convite continua utilizável;
  - nenhum token na resposta.
- **Verificação inversa:**
  - sem a trava, 5 testes falham; no das três operações, o aceite e o
    login terminam com sucesso durante a suspensão (a janela);
  - o código foi restaurado e conferido por hash.
- **Suítes completas:**
  - PostgreSQL descartável: **503 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **480 aprovados, 44 pulados, 0 falhas**.
  - Os cinco arquivos de concorrência passaram em 3 execuções seguidas,
    50 aprovados em cada.

### 5.10 Suspensões e revogações simultâneas da mesma conta (sem commit)

> **Situação de auditoria:** problema confirmado pelo Codex; correção
> **pendente de auditoria**. A correção do aceite (§5.9) foi aprovada pelo
> Codex e versionada (`73d87dd`).

A conta passou a ser travada sempre, antes de conferir se ainda há espaço
ativo. Detalhes, causa e premissa de isolamento em
`docs/ExpoGo_F61_Identidade.md` §16.

**Testes** (`tests/test_owner_spaces_race.py`, PostgreSQL, determinísticos
com `pg_locks`, conferindo o estado persistido):
- **premissa:** o isolamento é `read committed`;
- **os dois últimos espaços ao mesmo tempo:** suspender + suspender,
  revogar + revogar, suspender + revogar e revogar + suspender;
  - a segunda operação espera a trava da conta, e nenhuma falha;
  - o portal fica encerrado: nenhuma sessão ativa, o token antigo dá 401
    e o login é recusado;
  - a sessão do app continua;
  - o estado de cada espaço ou vínculo fica conferido;
- **terceiro espaço ativo:** o portal continua, só para ele;
- **reabilitação:** não devolve a sessão encerrada; só um novo login
  vale;
- **8 rodadas com largada simultânea:** nenhuma falha de banco, e o
  portal encerrado em todas;
- **login com a suspensão do penúltimo e depois do último espaço:** o login
  espera a trava e entra; a última suspensão encerra a sessão criada;
- **falha de commit** (também no SQLite): na última suspensão, a
  suspensão e o encerramento do portal são desfeitos juntos.

**Teste ajustado** em `tests/test_portal_login_race.py`:
- **Por que mudou:** com vários espaços, o login e a suspensão agora
  disputam a trava da conta. O teste anterior executava as duas operações
  na mesma thread e travaria.
- **Como ficou:** usa a ordem forçada nas duas ordens e mantém o requisito
  funcional, a sessão continuar válida com outro espaço ativo.

**Verificação inversa:**
- sem a trava antecipada, 9 testes falham;
- numa sondagem temporária, as duas suspensões terminaram sem esperar,
  sobrou 1 sessão de portal ativa e o token antigo respondeu 200 em `/me`;
- o código foi restaurado e conferido por hash.

**Suítes completas:**
- PostgreSQL descartável: **513 aprovados, 21 pulados, 0 falhas**;
- SQLite: **481 aprovados, 53 pulados, 0 falhas**;
- os seis arquivos de concorrência passaram em 3 execuções seguidas, 60
  aprovados em cada.

### 5.11 E4.3: convites e revogação do acesso principal (sem commit)

> **Situação de auditoria:** a E4.3 está **pendente de auditoria
> independente do Codex**. A correção das suspensões e revogações
> simultâneas (§5.10) foi aprovada pelo Codex e versionada (`7bffd10`).

**Rotas** (`app/web_spaces.py`), `POST`, com administrador logado, CSRF,
isolamento por edição e espaço e os serviços da E1 com a entrega manual
da E2:

| Rota | Campos | Efeito |
|---|---|---|
| `.../acessos/{public_id}/convite` | `email`, `versao`, `confirmar` (na reemissão) | gera o convite (`invite_owner` com `ManualDelivery`) e responde **200 com o código**, depois do commit |
| `.../acessos/{public_id}/convites/{invitation_id}/revogar` | `confirmar=sim` | revoga o convite pendente (`revoke_owner_invitation`); convite de outro espaço, de funcionário ou inexistente: 404 |
| `.../acessos/{public_id}/revogar-acesso` | `confirmar=sim` | revoga o acesso principal ativo (`revoke_owner`) |

**Proteção contra envio duplicado:**
- **Versão no formulário:** o formulário de emissão leva a "versão" dos
  convites do espaço, que é o id do convite de acesso principal mais
  recente (`last_owner_invitation_id`, 0 se nunca houve).
- **Conferência sob a trava:** `invite_owner(expected_last=...)` confere a
  versão **depois de travar o espaço** (`FOR NO KEY UPDATE`), que toda
  emissão já toma.
  - Duas requisições com o mesmo formulário ficam em série nessa trava.
  - A segunda encontra a versão mudada pela primeira e é recusada (409
    `stale_form`), sem gerar código e sem revogar o convite da primeira.
  - Vale para o envio duplo, a atualização da página que reenvia o POST e
    o formulário antigo de outro administrador.
- **Sem o problema ABA:** os ids só crescem e só uma emissão nova muda a
  versão. Revogar o convite não devolve a versão anterior, então o
  formulário antigo continua recusado.
- **Por que versão, e não nonce em tabela:**
  - a garantia é a mesma, um consumo único e atômico no servidor;
  - não exige migração nem gravar no banco a cada abertura da página;
  - também recusa formulários que mostravam um estado já superado.
- **Confirmação da reemissão:** é conferida antes da trava. Isso é seguro
  porque uma pendência só surge com um convite novo, que muda a versão e
  faz o serviço recusar o formulário.

**Entrega manual segura:**
- O carteiro (`ManualDelivery`) é desta requisição.
- A rota confirma a transação (`_transact`, o núcleo do `_attempt` da
  E4.1) e **só então** retira o código do carteiro e monta a página. Com
  qualquer erro, a transação é desfeita e nenhum código é mostrado.
- **A página do código:**
  - avisa "Não foi enviado", com entrega manual;
  - mostra o destinatário, a validade (7 dias), o uso único pela conta
    verificada com o e-mail e o código;
  - mostra o link `<base>/convite#t=<código>`, no mesmo formato da linha
    de comando (`mailer.manual_invitation_link`, agora usado pelas duas),
    e "Link não disponível" sem `EXPOGO_INVITE_BASE_URL`;
  - tem botões de copiar e instruções;
  - cabeçalhos: `Cache-Control: no-store`, `Pragma: no-cache` e
    `Referrer-Policy: no-referrer`; sem redirecionamento.
- **Onde o código não aparece:** banco (só o hash), histórico, sessão,
  cookie, mensagem, URL, logs e páginas seguintes. Atualizar a página
  reenvia o POST, que é recusado pela versão. Não há como recuperar o
  código.

**Telas:** no card "Convites de acesso principal" do detalhe:
- formulário "Gerar convite" ou, se já houver pendente, "Gerar novo
  código" com confirmação;
- "Revogar" em cada convite pendente (ou expirado), com confirmação;
- "Revogar acesso principal" quando há acesso ativo, com confirmação;
- espaço suspenso: aviso, sem formulário;
- edição arquivada: nenhum formulário.

**Testes:**
- **`tests/test_web_space_invites.py`** (21 casos, SQLite e PostgreSQL):
  - geração; link no formato da linha de comando;
  - reemissão com confirmação, que invalida o anterior;
  - mesmo formulário duas vezes; formulário antigo depois de revogar;
  - e-mail inválido; espaço suspenso ou com acesso principal;
  - revogar convite; convite de outro espaço ou de funcionário (404);
  - revogar o acesso principal: sessões, histórico, nenhuma sessão
    reativada;
  - outro espaço preservado;
  - login obrigatório; CSRF; outra edição; edição arquivada;
  - o código não vaza (banco, cookie decodificado, cabeçalhos, logs,
    páginas);
  - falha de commit (`XX000` e `40P01`): nenhum código, nada gravado e o
    formulário continua utilizável.
- **`tests/test_web_space_invites_concurrency.py`** (3, PostgreSQL):
  - mesmo formulário em duas requisições HTTP simultâneas, 6 rodadas: uma
    responde 200 com o código, a outra 303; um único convite, pendente, o
    do código mostrado;
  - reemissão × aceite, nas duas ordens (`pg_locks`).
- **Revogação × login:** coberta nas duas ordens por
  `test_portal_login_race.py`, com o mesmo `revoke_owner`.
- **Verificação inversa:** sem a conferência da versão, as duas
  requisições simultâneas respondem 200 (dois códigos, o segundo revoga o
  primeiro) e 3 testes falham; o código foi restaurado e conferido por
  hash.
- **Suítes completas:**
  - PostgreSQL descartável: **537 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **502 aprovados, 56 pulados, 0 falhas**;
  - os sete arquivos de concorrência passaram em 2 execuções seguidas.
- **Regressão:** a saída da linha de comando (`space-invite-owner
  --manual`) não mudou; os testes da E2 passaram.

### 5.12 E4.3: correção do bloqueador da auditoria (revogação por formulário antigo)

> **Situação de auditoria:** a auditoria independente do Codex reprovou a
> E4.3 por este único bloqueador e aprovou a proteção da emissão por
> versão (mantida sem mudança). A correção está **pendente de
> reauditoria**.

- **Causa:** o formulário "Revogar acesso principal" mostrava o
  responsável, mas enviava só o CSRF e a confirmação. `revoke_owner`
  revogava o acesso principal ativo **no momento do POST**. Cenário
  concreto:
  1. o administrador A abre o formulário para revogar João;
  2. o administrador B revoga João;
  3. Maria aceita um convite novo;
  4. o formulário antigo de A revogava Maria.

  O mesmo acontecia com uma nova concessão para o próprio João.
- **Identificador da concessão:** `"<id do vínculo>:<id do convite que a
  concedeu>"` (`exhibitor_access.owner_grant`).
  - O papel de acesso principal só é concedido pelo aceite de um convite
    (`accept_invitation`, que grava `membership.invitation_id`), e cada
    convite é de uso único.
  - Por isso, duas concessões sucessivas sempre têm convites diferentes,
    mesmo para a mesma conta e a mesma linha de vínculo (que é
    reaproveitada).
  - Só o id do vínculo, ou só a conta, não bastaria.
  - Sem migração: usa dados existentes.
- **Verificação:**
  - o detalhe põe a concessão mostrada no formulário (`concessao`);
  - `revoke_owner(expected_grant=...)` a confere **depois** de travar o
    espaço e o vínculo (a ordem já auditada) e **antes** de qualquer
    alteração;
  - se o acesso principal ativo não for mais essa concessão (revogado,
    substituído, reconcedido; ou concessão ausente ou forjada), a
    operação é recusada (409 `stale_form`);
  - na recusa: nada é revogado, nenhum histórico é criado e nenhuma
    sessão é tocada;
  - a linha de comando não usa o parâmetro e não mudou.
- **Botões de copiar:** passam a detectar a ausência de
  `navigator.clipboard` e a rejeição de `writeText`, e avisam que é
  possível copiar manualmente. O código não muda.

**Testes:**
- **`tests/test_web_space_invites.py`** (+8 casos, SQLite e PostgreSQL):
  - João substituído por Maria: o formulário antigo é recusado, e Maria
    continua com as sessões, sem histórico novo;
  - nova concessão da mesma conta (mesma linha de vínculo, outro
    convite): o formulário antigo é recusado e o atual funciona;
  - a mesma revogação duas vezes: só a primeira vale;
  - concessão ausente ou forjada;
  - falha de commit (`XX000` e `40P01`): nada revogado e sessões intactas;
  - o teste da revogação válida confere que foi revogada exatamente a
    concessão mostrada.
- **`tests/test_web_space_invites_concurrency.py`** (+5, PostgreSQL):
  - a mesma revogação em duas requisições HTTP simultâneas, 3 rodadas:
    uma revoga, a outra é recusada, e há um só histórico;
  - revogação desatualizada × aceite de Maria: o aceite trava o espaço, a
    revogação espera e é recusada, e Maria continua;
  - revogação com concessão × login, nas duas ordens;
  - duas reemissões simultâneas com a mesma versão, 4 rodadas: só uma
    prevalece, e o convite pendente é o do código mostrado.
- **Correção de teste:** as asserções da mensagem de sucesso passaram a
  usar o texto exclusivo da mensagem. O rótulo do histórico ("Acesso
  principal revogado") também aparece na página e mascarava a
  diferença.
- **Verificação inversa:**
  - sem a conferência da concessão, 8 testes falham;
  - as duas revogações simultâneas não dependem da correção, porque a
    segunda já não tinha efeito;
  - o código foi restaurado e conferido por hash.
- **Suítes completas:**
  - PostgreSQL descartável: **550 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **510 aprovados, 61 pulados, 0 falhas**.

### 5.13 E4.3: formulário de revogação montado com uma leitura só

> **Situação de auditoria:** bloqueador da reauditoria do Codex,
> corrigido e **pendente de nova auditoria**. A conferência no POST e a
> identidade da concessão (§5.12) foram aprovadas e não mudaram.

- **Causa:** o GET do detalhe lia o e-mail do responsável numa consulta
  (`_summary`) e a concessão em outra (`active_owner` na rota). Em `READ
  COMMITTED`, uma troca de responsável entre as duas consultas fazia o
  formulário mostrar João com a concessão de Maria. O POST, então,
  revogava Maria, embora o administrador tivesse confirmado João. Isso
  foi reproduzido em execução pelo teste abaixo, no código anterior.
- **Correção:**
  - `space_overview._owner` lê o e-mail, o id do vínculo e o id do
    convite **na mesma consulta** (`OwnerView(email, grant)`);
  - `space_detail` faz essa leitura uma vez só e a usa no card "Situação"
    (`_summary(..., owner_known=True)`), no formulário de revogação
    (texto, campo `concessao` e a condição de mostrá-lo) e no formulário
    de convite;
  - a segunda consulta da rota foi removida;
  - sem responsável ativo, não aparece formulário de revogação;
  - nenhuma trava nova no GET e nenhuma migração;
  - a conferência `expected_grant` do POST segue igual: se o responsável
    mudar depois da montagem, o formulário continua sendo recusado.
- **Teste determinístico**
  (`tests/test_web_space_revoke_form_race.py`, PostgreSQL):
  - **Como intercala:** um gancho `before_cursor_execute` troca o
    responsável (João ⇄ Maria, numa conexão separada e confirmada) antes
    de **cada** consulta do GET, um ponto por vez, cobrindo todos os
    pontos do GET.
  - **O que confere em cada ponto:**
    - o e-mail mostrado e a concessão enviada são do mesmo responsável,
      e o card "Situação" mostra o mesmo;
    - se o formulário é do anterior, o POST é recusado, sem histórico de
      revogação, e o atual continua;
    - se é do novo, a concessão é a do novo.
  - **Sem `sleep`:** a troca é síncrona, no ponto exato.
  - **No código anterior**, o teste falha: no ponto 10, a página mostra
    `joao@a.com` com a concessão de Maria.
- **Achado preexistente (E3), não corrigido:** `invitation_history` lê
  as permissões de cada convite com uma consulta por convite
  (`i.permission_rows`): é um N+1 no detalhe do espaço, que cresce com o
  histórico de convites. A correção proposta é carregar as permissões de
  uma vez (`selectinload`), e precisa de autorização.
- **Suítes completas:**
  - PostgreSQL descartável: **551 aprovados, 21 pulados, 0 falhas**;
  - SQLite: **510 aprovados, 62 pulados, 0 falhas**.

### 5.14 E4.4: integração, regressão e validação (sem commit)

> **Situação de auditoria:** a E4.3 foi aprovada pelo Codex e versionada
> (`04f1a49`). A E4.4 está **pendente de auditoria independente**.

**Fluxo integrado** (`tests/test_f62_fluxo_integrado.py`): só pelas rotas
HTTP reais, sem mocks, com o estado gravado conferido.
- **O caminho principal, de ponta a ponta:**
  1. edição e cadastros pelo painel;
  2. espaço criado já associado e outro associado depois;
  3. habilitação, inclusive repetida;
  4. convite gerado, entregue à mão e aceito pela conta verificada, com
     uso único;
  5. login no portal e espaços permitidos (`/me/exhibitors`; espaço sem
     vínculo: 404);
  6. emissão, reemissão e revogação do convite de outro espaço, com os
     códigos antigos recusados;
  7. suspensão e reabilitação, com o portal mantido pelo outro espaço;
  8. revogação do acesso principal no primeiro espaço (o portal continua)
     e no último (o portal é encerrado e o app continua; reabilitar não
     devolve nada);
  9. histórico de cada espaço, na ordem, e a página sem nenhum código.
- **Caminhos de erro:**
  - convite expirado;
  - conta de outro e-mail;
  - convite com acesso principal ativo;
  - formulário com versão errada;
  - edição arquivada pela rota do painel: sem formulários e com as ações
    recusadas sem mudar nada;
  - sem login.

**Custo do detalhe (N+1 da E3, corrigido):**
- `invitation_history` passou a carregar as permissões dos convites com
  `selectinload`, e não uma consulta por convite.
- Teste (`tests/test_web_space_detail_queries.py`), com 3 e com 43
  convites:
  - antes: serviço 16 → 56 e página 27 → 67 consultas;
  - depois: 15 e 26 nos dois casos;
  - a ordem, as permissões e a situação dos convites foram conferidas.

**Validação visual:**
- **Como foi feita:**
  - Chrome sem interface, controlado pelo protocolo DevTools (CDP) com
    um cliente websocket mínimo da biblioteca padrão (sem dependências
    novas);
  - painel real em `127.0.0.1`, banco SQLite descartável e dados
    fictícios;
  - 12 capturas em 1366 px e 390 px;
  - na página do código, o código e o link foram **mascarados antes** de
    cada captura;
  - o banco e o perfil do navegador foram apagados no fim;
  - as capturas ficaram fora do repositório.
- **Conferido:**
  - lista, inclusive a vazia;
  - detalhe pendente, ativo e suspenso;
  - criação com associação pelo formulário;
  - habilitação;
  - suspensão sem confirmação (recusada pelo servidor);
  - geração de convite e página do código;
  - volta ao detalhe sem o código;
  - histórico;
  - largura reduzida, sem rolagem horizontal da página.
- **Defeitos encontrados e corrigidos:**
  1. **Menu sem a situação da edição** nas páginas de acesso ("revisão 1
     ·" sem nada depois). As páginas da E3 passavam `status_labels` (da
     situação do espaço), que sobrescrevia os rótulos da edição usados
     pelo menu. A chave foi renomeada para `space_status_labels`, e há
     teste de regressão.
  2. **Tabelas cortadas em 390 px** (colunas inacessíveis): elas não
     estavam em `.table-wrap`, o envoltório com rolagem horizontal que as
     outras telas usam. As 6 tabelas foram envolvidas.
  3. **Aviso de falha da cópia longe dos botões** (no fim da página): foi
     movido para logo abaixo dos botões de copiar.
- **Limitações:**
  - no Chrome sem interface a área de transferência é negada, então só o
    caminho de falha da cópia (aviso para copiar manualmente) foi
    observado; a cópia bem-sucedida não foi verificada;
  - as mensagens do painel usam o mesmo estilo (verde) para sucesso e
    erro, um padrão anterior ao painel de acessos que não foi alterado;
  - a rolagem dentro do envoltório das tabelas não foi exercitada (a
    captura só mostra a tabela cortada na borda do envoltório).

**Suítes completas:**
- PostgreSQL descartável: **555 aprovados, 21 pulados, 0 falhas**;
- SQLite: **514 aprovados, 62 pulados, 0 falhas**;
- os oito arquivos de concorrência passaram (69 aprovados).

## 6. E5: validação final da F6.2

> **Situação de auditoria:** a E4.4 foi aprovada pelo Codex e versionada
> (`b10c486`). A E5 (validação e duas correções pequenas) está **pendente
> de auditoria independente** e **sem commit**.

### 6.1 Matriz de funcionalidades

| Funcionalidade prevista | Implementação | Evidência de teste | Situação | Limitação conhecida |
|---|---|---|---|---|
| Espaço por expositor e edição; associação explícita ao cadastro, copiada entre revisões (E1) | `exhibitor_access.create_space`, `link_exhibitor`, `unlink_exhibitor`, `copy_space_links` | `test_space_admin.py`, `test_space_admin_concurrency.py` | Concluída | — |
| Habilitar, suspender e reabilitar (E1, E4.2) | `enable_space`, `suspend_space`; rotas `/habilitar` e `/suspender` | `test_space_admin.py`, `test_web_space_status.py`, `test_owner_spaces_race.py` | Concluída | — |
| Convite do acesso principal de uso único, 7 dias, só pela conta verificada do e-mail (E1) | `invite_owner`, `accept_invitation` | `test_space_admin.py`, `test_accept_suspend_race.py`, `test_f62_fluxo_integrado.py` | Concluída | — |
| Entrega manual segura (E2), pela linha de comando e pelo painel | `ManualDelivery`, `space-invite-owner --manual`, página do código | `test_invite_manual.py`, `test_web_space_invites.py` | Concluída | Sem envio automático por e-mail |
| Telas de consulta (E3) | `web_spaces.py`, `space_overview.py`, templates | `test_web_spaces.py`, `test_web_space_detail_queries.py` | Concluída | Sem paginação (adequado a centenas de espaços) |
| Criar e associar pelo painel (E4.1) | rotas `POST /acessos`, `/associar`, `/desassociar`; `_attempt` | `test_web_space_actions.py`, `test_web_space_actions_concurrency.py` | Concluída | Seletor de cadastros sem busca |
| Convites pelo painel: gerar, reemitir, revogar e revogar o acesso principal (E4.3) | rotas `/convite`, `/convites/{id}/revogar`, `/revogar-acesso`; versão dos convites; concessão | `test_web_space_invites*.py`, `test_web_space_revoke_form_race.py` | Concluída | — |
| Fluxo integrado (E4.4) | — | `test_f62_fluxo_integrado.py` | Concluída | — |
| Coordenação das sessões de portal (correções F6.1) | `open_portal_session`, trava da conta, trava do espaço no aceite | `test_portal_login_race.py`, `test_owner_spaces_race.py`, `test_accept_suspend_race.py` | Concluída | Depende de `READ COMMITTED` (protegida por teste) |
| **Futuras (fora do escopo atual)** | — | — | Não iniciadas | Envio automático por SMTP; gestão de funcionários pelo administrador global; paginação |

### 6.2 Revisão de segurança

Conferida no código atual e nos testes, sem reabrir decisões aprovadas:

- **Autenticação e sessões:**
  - Argon2id e geração das credenciais (`authentication_expired`);
  - sessões confirmadas antes da resposta;
  - **app e portal separados** pela finalidade da sessão
    (`test_finalidade_da_sessao`);
  - uma sessão de portal ativa por conta.
- **Rotas do painel:** uma conferência estática das 8 rotas `POST` de
  acesso mostrou que todas exigem administrador, CSRF, a edição e o espaço
  (404 fora deles) e passam por `_attempt`/`_transact`.
- **Permissões do portal:**
  - conferidas espaço a espaço (`authz.py`);
  - espaço sem vínculo: 404; espaço suspenso: `space_unavailable`.
- **Espaço, edição e cadastro:**
  - associação só na revisão atual e editável (D7);
  - um cadastro por espaço; isolamento entre edições.
- **Convites:**
  - só o hash é gravado;
  - uso único (consumo condicional), expiração e aceite só pela conta
    verificada do e-mail;
  - reemissão revoga o anterior;
  - o código não aparece no histórico, na sessão, no cookie, na URL ou
    nos logs (`test_codigo_nao_vaza`).
- **Formulários obsoletos:**
  - emissão protegida pela versão dos convites (sob a trava do espaço);
  - revogação protegida pela concessão (vínculo + convite), conferida sob
    a trava e lida numa só consulta no GET.
- **Concorrência:** cobertura de 8 arquivos determinísticos ou de
  disputa:
  - login × suspensão e revogação;
  - aceite × suspensão;
  - suspensões e revogações simultâneas da mesma conta;
  - criação × arquivamento;
  - envio duplo; reemissão × aceite;
  - troca do responsável durante o GET.
- **Rollback:** desfeito antes de qualquer resposta de erro; falhas de
  commit testadas em todas as ações.
- **Histórico:** uma linha por ação efetiva, com o administrador e o canal
  (`email` ou `manual`); nenhuma para tentativas recusadas.
- **Resultado:** nenhum defeito de segurança encontrado na revisão final.

### 6.3 Validação visual final

- **Como foi feita:**
  - Chrome sem interface, controlado pelo protocolo DevTools (CDP), com o
    cliente websocket mínimo do scratchpad;
  - painel real em `127.0.0.1`, banco SQLite descartável e dados
    fictícios (inclusive uma edição arquivada);
  - o código do convite ficou só na memória do roteiro e foi mascarado
    antes das capturas;
  - o banco e os perfis do navegador foram apagados no fim.
- **Cópia (pendência da E4.4):**
  - com a permissão de área de transferência concedida
    (`Browser.grantPermissions`), os botões copiam **exatamente** o
    código e o link exibidos, e os dois mostram "Copiado";
  - o link termina com `#t=<código>`;
  - a comparação foi feita dentro da página, e só o resultado
    (verdadeiro ou falso) saiu dela;
  - depois, a área de transferência foi sobrescrita com um texto neutro.
- **Tabelas em 390 px (pendência da E4.4):**
  - as 7 tabelas medidas (lista e detalhes ativo e suspenso) rolam na
    horizontal até a última coluna, que fica visível;
  - a página não rola na horizontal.
  - **Correção de diagnóstico da E4.4:** em até 860 px, o CSS do painel
    já torna a própria tabela rolável (`.list { display: block;
    overflow-x: auto }`). As tabelas da E4.4 não estavam inacessíveis; a
    captura estática só mostrava a borda.
  - O envoltório `.table-wrap` acrescentado na E4.4 é redundante, mas
    inofensivo, e segue o padrão de `edition_detail.html`.
  - Uma regra `min-width` testada nesta etapa piorava o comportamento
    (duas áreas de rolagem) e foi revertida antes da entrega.
- **Mensagens:** as de erro e as de sucesso usavam o mesmo estilo verde.
  - **Correção pequena:** `_redirect(..., error=True)` marca a mensagem;
    o template base aplica `flash-error` (as cores da classe `.error`
    existente) e `role="alert"`.
  - Só os erros das ações de acesso usam a marca; o restante do painel
    não mudou.
  - Há teste de regressão, e a marca não passa para a mensagem seguinte.
- **Também conferidos:**
  - navegação (link de volta e item do menu);
  - edição arquivada sem formulários;
  - espaço suspenso sem formulário de convite;
  - o código ausente do detalhe, da lista e da página aberta de novo.
- **Limitação:** a validação foi automatizada (Chrome sem interface), não
  feita por uma pessoa num navegador comum.

### 6.4 Testes finais

- **PostgreSQL descartável, completa:** **556 aprovados, 21 pulados, 0
  falhas**.
- **SQLite, completa:** **515 aprovados, 62 pulados, 0 falhas**.
- **Direcionados da F6.2 (PostgreSQL):** 132 aprovados, 9 pulados (os
  testes da linha de comando da E2, que usam um banco SQLite próprio e
  rodam na suíte SQLite), 0 falhas.
- **Concorrência (PostgreSQL):** 69 aprovados, 0 falhas.
- `git diff --check` sem problemas.

### 6.5 Histórico de commits da F6.2

`60725c9` E1 · `bc94582` E2 · `6682a5b` E3 · `a85385f` correção F5.4
(N+1) · `ead3f21` E4.1 · `f36a5b6` E4.2 · `1eaf71a` login no portal ×
suspensão/revogação · `73d87dd` trava do espaço no aceite · `7bffd10`
encerramento do portal serializado por conta · `04f1a49` E4.3 ·
`b10c486` E4.4.

### 6.6 Limitações e pendências futuras (fora do escopo atual)

- **Antes da produção:**
  - provedor de e-mail (SMTP), hoje só entrega manual;
  - cookie de sessão com `cookie_secure` em HTTPS;
  - URL base dos convites em HTTPS.
- **Melhorias:**
  - paginação para milhares de espaços;
  - busca no seletor de cadastros;
  - estilo de erro também nas demais telas do painel (fora das de
    acesso).
- **Premissa:** isolamento `READ COMMITTED`, protegido por teste.
- **Auditoria:** a E5 está pendente de auditoria independente do Codex.

### 6.7 Conclusão técnica

**APTA COM RESSALVAS.**
- Todas as funcionalidades previstas da F6.2 estão implementadas e
  testadas, as suítes passam e não há defeito bloqueante.
- As ressalvas são as limitações documentadas em §6.6 e a auditoria
  pendente da E5. A conclusão técnica e acadêmica do módulo não equivale a
  prontidão para produção.

## 7. Correções da auditoria E5 (2026-11-03, sem commit)

Parecer da auditoria E5 do Codex: **NÃO APTA**, por três achados de
concorrência e uma incompatibilidade com a administração delegada. O
relatório original não estava disponível no repositório; as correções
seguem o resumo dos achados e a investigação do código.

### 7.1 Causa raiz

| Achado | Causa raiz |
|---|---|
| 1. Autorização desatualizada | `_require_team_manager` conferia o vínculo e o espaço do ator **lidos pela rota**, antes de qualquer trava, e só travava a edição (`FOR SHARE`, compatível com a suspensão). Uma suspensão do espaço, a revogação do acesso principal ou uma mudança no vínculo do ator, confirmada enquanto a requisição esperava, não era vista. |
| 2. Revogação × aceite | `revoke_invitation` lia o convite sem trava e gravava `revoked_at` pela unidade de trabalho do ORM (`UPDATE … WHERE id`), sem condição. Se um aceite confirmava no meio, o convite ficava **aceito e revogado**, e a resposta era 204. |
| 3. Emissões simultâneas | `_create_invitation` só serializava quando o destinatário já tinha **conta e vínculo** no espaço. Sem isso, nada travava: duas emissões não viam o convite uma da outra, e ficavam dois pendentes com permissões diferentes. |
| 4. Administração delegada | O modelo só permitia ao funcionário `publicacoes.publicar`, as rotas da equipe exigiam o papel `responsavel`, e o portal aceitava só o acesso principal. |

Os cenários 1 a 3 foram executados contra o código anterior (HEAD
`eb511ee`, numa worktree temporária, no PostgreSQL descartável) e
reproduziram os defeitos:
- a emissão não esperou a suspensão, e o convite foi criado num espaço
  suspenso;
- o responsável já revogado conseguiu convidar;
- o convite ficou aceito e revogado, com resposta de sucesso;
- duas emissões deixaram 2 convites pendentes para o mesmo e-mail.

### 7.2 Ordem das travas (escritas da equipe)

As escritas da equipe passam a seguir a mesma ordem das ações do
administrador, por `_lock_team`:

1. **espaço** (`FOR NO KEY UPDATE`);
2. **edição** (`FOR SHARE`);
3. **vínculos** do ator e do alvo, juntos e em ordem crescente de id, com
   valores e permissões relidos;
4. revalidação do ator: espaço ativo, vínculo ativo, conta ativa e
   `equipe.gerir`;
5. convites → histórico → **contas** (em ordem crescente de id) →
   sessões.

As escritas da equipe são: emitir e revogar convites, alterar permissões
e o estado de funcionários.

Como o espaço é a primeira trava de todas as mudanças de vínculo
(administrador e equipe), as escritas de um mesmo espaço ficam em série. O
aceite trava o espaço em modo compartilhado (`FOR SHARE`) e fica em série
com todas elas. O login no portal trava só a conta. Não há ciclo.

A suspensão do espaço encerra o portal do acesso principal **e dos
delegados**, com as contas travadas em ordem crescente.

### 7.3 Convites

- **Revogação:** transição condicional (`UPDATE … WHERE` pendente), sob a
  trava do espaço. A resposta é o estado gravado:
  - aceite antes da revogação: 409 `invitation_closed`, e o convite
    continua só aceito;
  - revogação antes do aceite: o aceite espera, encontra o convite
    revogado e é recusado com `invalid_invitation`.
- **Emissão:** sob a trava do espaço, mesmo sem conta ou vínculo do
  destinatário. A segunda emissão espera a primeira e a substitui.
- **Última defesa no banco:** índice único parcial `uq_convite_pendente`
  (`space_id`, `email`) para os convites nem aceitos nem revogados. Uma
  violação vira 409 `concurrent_change`.
- **Convite emitido por quem perdeu o poder:** no aceite, um convite de
  funcionário só vale se quem o emitiu ainda gerir a equipe do espaço e
  puder conceder as permissões dele. Isso cobre o delegado que perdeu a
  delegação e o acesso principal revogado.

### 7.4 Administração delegada (regras implementadas)

| Regra | Implementação |
|---|---|
| Responsável principal único | Inalterado (`uq_space_responsavel_ativo`; só o administrador do ExpoGo convida ou revoga) |
| Delegação | Funcionário com `equipe.gerir`; o papel continua `funcionario` |
| Quem delega | Só o responsável concede, altera ou retira `equipe.gerir` |
| O que o delegado concede | Só as permissões que ele tem, **sem** `equipe.gerir` (sem cadeia de delegados) |
| Quem o delegado altera | Só funcionários cujas permissões ele pode conceder: nunca outro delegado nem o acesso principal (`owner_only` / `forbidden`) |
| Convites | O delegado convida dentro do que pode conceder; não revoga convites que concedem mais (`owner_only`) |
| Autoelevação | Recusada: o próprio vínculo (`self_change`), o próprio e-mail (`self_invitation`), conceder `equipe.gerir` ou o que não tem (`permission_not_grantable`) |
| Portal | Acesso principal ativo **ou delegado ativo**, num espaço ativo (`portal_eligible`) |
| Revogação da delegação | Retirada de `equipe.gerir`, suspensão ou revogação do delegado: as sessões de portal são encerradas (se ele não administrar outro espaço ativo); a sessão do app continua |
| Isolamento | O contexto continua por espaço; vínculo ou espaço de outra empresa responde 404 |

**Exclusivo do responsável principal:**
- conceder, alterar ou retirar a delegação;
- alterar vínculos de delegados;
- revogar convites que concedem a delegação.

**Exclusivo do administrador do ExpoGo:**
- habilitar e suspender o espaço;
- convidar, revogar ou trocar o acesso principal;
- associar cadastros.

**Fora desta etapa:** a delegação não abre funções que ainda não existem
(publicações no feed e estatísticas).

### 7.5 Migração

`0013_convite_pendente_unico`:
- fecha os pendentes duplicados de um banco existente, mantendo o mais
  recente de cada espaço e e-mail (nenhum convite é apagado);
- cria `uq_convite_pendente`.

O `downgrade` remove só o índice.

### 7.6 Testes e resultados

`tests/test_e5_auditoria.py` (24 testes):
- **Regras, nos dois bancos:**
  - delegação autorizada sem transferir a titularidade;
  - funcionário comum recusado;
  - autoelevação recusada;
  - delegado contra outro delegado e contra convites que concedem mais;
  - revogação da delegação e a sessão de portal existente;
  - suspensão e revogação do delegado;
  - suspensão do espaço;
  - isolamento entre empresas;
  - convite de emissor que perdeu a delegação;
  - revogação de convite aceito;
  - índice;
  - migração com duplicados.
- **Concorrência determinística (PostgreSQL):** a primeira transação fica
  aberta e a espera da segunda é conferida em `pg_locks`:
  - suspensão do espaço, revogação do acesso principal, revogação,
    suspensão e retirada da delegação do ator, cada uma confirmada
    enquanto a escrita esperava;
  - aceite × revogação nas duas ordens;
  - emissões simultâneas sem vínculo do destinatário, nas duas ordens, com
    permissões diferentes;
  - inserção direta que escapa da trava, recusada pelo índice.

Ajustados, por causa da regra nova:
- `test_convite_de_funcionario_nao_concede_privilegios_indevidos`: o
  responsável agora pode conceder as quatro permissões; continuam
  recusados a permissão desconhecida e o campo de papel;
- `test_sem_autoelevacao`: a concessão de `equipe.gerir` pelo responsável
  deixou de ser autoelevação; continua a recusa da permissão desconhecida.

| Suíte | Resultado |
|---|---|
| SQLite completa | 529 aprovados, 72 pulados, 0 falhas |
| PostgreSQL descartável completa | 580 aprovados, 21 pulados, 0 falhas |
| E5 no PostgreSQL | 24 aprovados |
| Cenários 1 a 3 no código anterior | defeitos reproduzidos (4 de 4) |

O PostgreSQL descartável foi publicado na porta 58433, porque a 55433 está
numa faixa reservada pelo Windows nesta máquina. O
`EXPOGO_PG_TEST_PORT` já previa a troca; nada foi configurado no sistema.

### 7.7 Riscos residuais

- **Conta desativada no meio da escrita:** a conta do ator é relida depois
  das travas, mas não é travada. Uma desativação confirmada entre essa
  leitura e o commit não é vista. Ela já encerra as sessões, e a
  requisição seguinte é recusada.
- **Escritas da equipe em série por espaço:** é um custo pequeno no volume
  previsto.
- **Prova dos testes de concorrência:** eles demonstram a ordem nos
  cenários cobertos, não a ausência de deadlock em todos os caminhos. A
  garantia é a regra de ordem do §7.2, que precisa valer em todo código
  novo.
- **Aceite do convite pelo emissor:** convites de funcionário emitidos por
  um acesso principal depois revogado deixam de valer, e um novo
  responsável precisa reemiti-los. É uma decisão desta correção.
- **Inalterado em relação ao §6.6:** SMTP, cookie seguro em HTTPS e URL dos
  convites em HTTPS.

## 8. Correções da segunda auditoria da E5 (2026-11-03, sem commit)

A auditoria de confirmação manteve o parecer **NÃO APTA**: três
problemas restantes e uma fragilidade nos testes. As correções do §7
continuam valendo; esta seção as complementa.

### 8.1 Causa raiz

| Problema | Causa raiz |
|---|---|
| A. Desativação concorrente da conta do ator | `_lock_team` relia `is_active` sem travar a conta. A desativação (`invalidate_credentials` → `_lock_account`) não conflitava com nenhuma trava da escrita, que continuava com a conta já desativada. |
| B1. Substituição de convite protegido | A emissão revogava o pendente do mesmo e-mail sem conferir se o ator poderia revogá-lo. O delegado não revogava diretamente um convite de delegação do responsável, mas o substituía emitindo outro. |
| B2. Reconvite de delegado | A emissão não olhava o vínculo existente do destinatário, e o aceite redefinia papel e permissões do vínculo. Um delegado retirava a delegação de outro por reconvite, sem passar pelas regras da alteração direta e sem encerrar o portal. |
| B3. Mesma brecha pela alteração direta (encontrada na revisão) | `set_staff_permissions`/`set_staff_status` fecham os convites pendentes do funcionário. O delegado podia invalidar assim um convite de delegação emitido pelo responsável. |
| C. Deadlock entre empresas | As contas eram travadas em **dois momentos** da mesma transação: a do alvo no serviço (encerramento do portal) e a do ator no fim da requisição (`touch_sessions`). Ana em A (alvo Bruno) e Bruno em B (alvo Ana) travavam Bruno→Ana e Ana→Bruno, um ciclo. `touch_sessions` ainda ordenava por id de sessão, não de conta. |
| Testes | `_esperando_trava` aceitava **qualquer** trava não concedida em `pg_locks`, de qualquer conexão. Isso podia dar falso positivo. |

### 8.2 Ordem das travas

**Antes (§7):**
- escrita da equipe: espaço → edição → vínculos → convites → histórico →
  conta do alvo → sessões; e, no fim da requisição, conta do ator →
  sessões;
- `touch_sessions`: contas na ordem dos ids de sessão.

**Depois (regra global):**

| Caminho | Ordem |
|---|---|
| Escrita da equipe (`_lock_team`) | espaço (`NO KEY UPDATE`) → edição (`SHARE`) → vínculos do ator e do alvo (crescente) → **contas do ator e do alvo, juntas e em ordem crescente, até o commit** → [vínculo do destinatário, na emissão] → convites → histórico → sessões. O portal do alvo e o último uso do ator só **retravam** contas já travadas |
| Ação do administrador | espaço → edição → vínculo → convites → histórico → contas (crescente) → sessões |
| Aceite | espaço (`SHARE`) → edição → vínculo → convite → histórico → conta de quem aceita → sessões (o último uso é a mesma conta) |
| Login, renovação, desativação, recuperação | só a conta → tokens → sessões |
| `touch_sessions` | contas em ordem crescente de **conta**; em regra, retrava |

A garantia não depende só de cada função. `identity._lock_account`
registra as contas travadas na transação (`Session.info`, limpo no fim da
transação externa por `after_transaction_end`). Travar uma conta de id
**menor** que outra já travada levanta `AccountLockOrderError`: uma
inversão vira erro imediato e determinístico, em qualquer caminho, inclusive
nos futuros, em vez de deadlock eventual. Quem precisa de várias contas usa
`identity.lock_accounts` (juntas, em ordem crescente). A autenticação
(`resolve_session`) só lê e não trava nada antes do serviço.

**Por que não há ciclo:**
- espaços e vínculos só são disputados dentro do mesmo espaço, e o espaço
  é sempre a primeira trava;
- convites e histórico são por espaço;
- o único recurso compartilhado entre espaços são as contas (e as sessões,
  depois delas), sempre em ordem crescente e numa única fase;
- a segunda trava de vínculo na emissão (a do destinatário) acontece sob
  a trava exclusiva do espaço, e nenhuma outra transação tem vínculos
  desse espaço travados nesse momento.

### 8.3 Correção A: conta do ator travada até o commit

`_lock_team` trava a conta do ator (e a do alvo) e revalida `is_active`
sob a trava. Desativação confirmada antes: a escrita espera e é recusada
com 401 `not_authenticated`, sem nenhuma alteração. Escrita confirmada
antes: a desativação espera, depois desativa e revoga as sessões. Não
depende de `touch_sessions`.

### 8.4 Correção B: reemissão, aceite e alteração direta

| Regra | Onde |
|---|---|
| A emissão confere o **vínculo existente** do destinatário (travado e relido). O acesso principal nunca é reconvidado; um vínculo não revogado com permissões que o ator não pode conceder só é reconvidado pelo responsável (`owner_only`) | `_check_issuance` |
| A emissão e a alteração direta conferem os **convites pendentes** que fechariam. Convite de acesso principal: nunca pela equipe (409 `owner_invitation_pending`). Convite com permissões além das do ator: só o responsável (`owner_only`) | `_check_pending_closable` (em `_check_issuance` e `_staff_target`) |
| O aceite revalida o **emissor** e também o vínculo existente que vai redefinir: o emissor precisa poder alterá-lo diretamente | `_issuer_still_grants` |
| Retirada legítima da delegação por reconvite do responsável: encerra o portal (se não houver outro espaço ativo); a sessão do app continua | `accept_invitation` |

Toda recusa deixa o convite protegido e o vínculo exatamente como estavam.
A concessão e a retirada de `equipe.gerir` continuam exclusivas do
responsável, agora por qualquer caminho: alteração direta, emissão,
substituição e aceite.

### 8.5 Sessões

| Evento | Portal | App |
|---|---|---|
| Retirada da delegação (alteração, reconvite do responsável), suspensão ou revogação do delegado | encerrado, se não administrar outro espaço ativo | mantida |
| Suspensão do espaço | encerrado para o acesso principal e os delegados sem outro espaço ativo | mantida |
| Desativação da conta | encerrado | encerrada |
| Tentativa recusada (convite ou alteração) | inalterado | inalterada |

### 8.6 Testes de concorrência

`tests/pg_sync.py`:
- lê o **PID** de cada transação participante antes de ela agir;
- só considera a espera quando `pg_blocking_pids(<segunda>)` contém a
  **primeira**;
- para cedo se a segunda terminou sem esperar;
- trata o prazo só como proteção contra teste travado.

O `_em_ordem` compartilhado e o teste de aceite e login durante a
suspensão passaram a usá-lo. Todos os testes de concorrência da F6.1 e da
F6.2 herdaram a verificação mais forte e continuaram passando.

Novos em `tests/test_e5_auditoria.py`:
- **Correção A:** desativação × escrita, nas duas ordens, conferindo
  permissões, histórico, conta e sessões.
- **Correção B:**
  - substituição de convite de delegação recusada (o convite é preservado;
    o responsável substitui legitimamente);
  - reconvite de outro delegado recusado (permissões e portal
    preservados);
  - promoção pendente protegida contra a alteração direta;
  - convite de acesso principal pendente não substituível pela equipe;
  - reconvite legítimo do responsável, que retira a delegação e o portal e
    mantém a sessão do app;
  - defesa no aceite contra convite forjado.
- **Correção C:**
  - delegações cruzadas entre duas empresas, com o último uso pendente,
    nas duas ordens: a segunda transação fica bloqueada pela primeira, as
    duas confirmam, sem alterações parciais, e as permissões, os papéis e
    as sessões ficam corretos;
  - a mesma sequência por HTTP, com respostas 200 e 403 coerentes;
  - guarda `AccountLockOrderError`.
- **Emissões simultâneas, agora em três casos:** substituição legítima nas
  duas ordens e substituição protegida recusada (`owner_only`).
- **Migração 0013 no PostgreSQL descartável:**
  - duplicados com o **mesmo instante** de criação (o id único decide);
  - o mais recente é preservado e os anteriores, revogados;
  - um convite aceito não é tocado;
  - nenhum convite é apagado;
  - o índice existe e recusa um segundo pendente;
  - `downgrade` até a base.

### 8.7 Riscos residuais

- **Guarda de ordem:** é uma verificação em tempo de execução, não uma
  prova estática. Um caminho novo que trave contas fora de ordem falha com
  `AccountLockOrderError`, o que deve aparecer nos testes desse caminho.
- **Prova dos testes de concorrência:** eles demonstram os cenários
  cobertos, não a ausência de deadlock em todos os caminhos. A garantia
  continua sendo a regra de ordem do §8.2.
- **Escritas da equipe em série por espaço** e **contas travadas até o
  commit:** custo pequeno no volume previsto.
- **Inalterado em relação ao §6.6:** SMTP e HTTPS antes da produção.

## 9. Situação da E5 (2026-11-03)

- As correções do §7 e do §8 foram consolidadas num commit local, que
  inclui a migração `0013`, os testes e esta documentação. As marcações
  "sem commit" das seções 7 e 8 descrevem o momento em que elas foram
  escritas.
- **A auditoria independente final da E5 está pendente.** O Codex estava
  indisponível no momento da consolidação. A E5 **não** está encerrada nem
  aprovada pela auditoria. Os pareceres registrados até aqui são os dois
  **NÃO APTA** que motivaram o §7 e o §8.
- **Revalidação antes do commit:** testes direcionados (E5, acesso,
  identidade, concorrência da F6.1 e da F6.2, fluxo integrado e migrações):
  - SQLite: 88 aprovados, 77 pulados;
  - PostgreSQL descartável: 164 aprovados, 1 pulado, 0 falhas.

  As suítes completas da rodada anterior continuam valendo: PostgreSQL com
  594 aprovados e SQLite com 537 aprovados.
