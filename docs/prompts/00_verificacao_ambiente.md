# Prompt Mestre — Módulo 0: Verificação de ambiente

> Use este prompt primeiro, antes do Módulo 1. Rode dentro da pasta do
> projeto (ExpoGo/), que já deve conter `CLAUDE.md` e `docs/requisitos_v2.md`.

---

Antes de implementar qualquer funcionalidade, verifique o ambiente de
desenvolvimento deste projeto (ExpoGo). Leia `CLAUDE.md` e
`docs/requisitos_v2.md` para entender o contexto — mas não implemente nada
deles ainda.

Execute `flutter doctor -v` e verifique especificamente o que é necessário
para o Módulo 1 (grafo + A* + tela mínima em Flutter/Dart, Android como
plataforma principal): Flutter SDK, Dart, toolchain Android (SDK, licenças
aceitas), um dispositivo/emulador disponível para rodar `flutter run`.

Regras:

- Se faltar alguma dependência de sistema que exija instalação, permissão
  administrativa, aceite de licença ou qualquer ação que modifique o sistema
  fora da pasta do projeto: **não instale nem altere nada automaticamente**.
  Pare e me diga exatamente o que está faltando, o comando ou passo que
  resolveria, e o que isso vai alterar no sistema — decido eu se prossigo.
- Se o ambiente já estiver adequado para o Módulo 1: apenas me informe que
  está pronto, com um resumo do que foi verificado (versão do Flutter, do
  Dart, status do Android toolchain, dispositivos disponíveis). **Não execute
  `flutter create`, não crie estrutura de projeto, não escreva código.** Essa
  é uma tarefa separada — o Módulo 1 é o próximo prompt, não este.

Independentemente do resultado (ambiente pronto ou faltando algo), registre
esta verificação como a primeira entrada de `docs/log_desenvolvimento.md`,
seguindo o template definido em `CLAUDE.md` (seção 26). Crie o arquivo agora
se ele ainda não existir.
