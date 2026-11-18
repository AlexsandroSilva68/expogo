# Feira simulada para a apresentação

`semear_feira_simulada.py` preenche um banco **separado** (`expogo_apresentacao`)
com o movimento fictício de visitantes sobre os dados **reais** da ABCasa 2026
(expositores, estandes, planta e rotas): contas de visitante fictícias
(`@apresentacao.expogo`, domínio inexistente; nenhum e-mail é enviado), rotas
pedidas, navegações, chegadas confirmadas, favoritos, visitas, publicações com
fotos, curtidas e comentários. DANI DECORAÇÕES é o expositor de destaque.

- Só roda com `EXPOGO_ADMIN_DATABASE_URL` terminando em `/expogo_apresentacao`
  e `EXPOGO_ADMIN_STORAGE_DIR` terminando em `plantas_apresentacao`.
- Grava um manifesto (`manifesto_apresentacao.json`) com tudo o que criou.
- O banco principal e o banco de demonstração não são tocados.
- Para descartar tudo: `DROP DATABASE expogo_apresentacao;` e apagar a pasta
  `plantas_apresentacao`.
