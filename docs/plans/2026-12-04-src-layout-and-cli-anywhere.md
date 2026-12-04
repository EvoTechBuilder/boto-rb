# Plano: código em `src/` e `boto` de qualquer pasta da solution

Status: concluído (2026-12-04)

Proposta aprovada: [0048](../proposals/0048-src-layout-and-cli-anywhere.md).

## Objetivo

- **Código em `src/`:** os projetos novos guardam o código em `src/`, com os
  mesmos namespaces, e o layout plano de hoje continua funcionando.
- **`boto` de qualquer pasta:** o CLI roda de qualquer pasta da solution e
  deduz o projeto pela pasta. Por isso o `boto add` deixa de gerar o `bin/`
  do projeto.
- **Aviso no `boto check`:** sobre um `Gemfile.lock` dentro de um projeto.

## Fora de escopo

- Depreciar o layout plano ou migrar solutions existentes (nada de
  `boto migrate-layout`).
- Mudar o spa: o `src/` dele é TypeScript e continua fora do loader Ruby.
- Apagar o `bin/` de projetos existentes: eles continuam funcionando.
- `src/` para o worker e o microservice, que ainda não têm arquivos.

## Decisões de desenho

- **`ProjectLayout`:**
  - **Quando um projeto usa o layout `src`:** quando o template não é
    frontend e existe a pasta `src/`.
  - **Pastas e `paths:`:** `folder(kind)` continua relativo à pasta do
    projeto, então as pastas padrão viram `src/models` etc. Os `paths:`
    continuam relativos à pasta do projeto.
  - **`migrations`:** fica em `db/migrations`.
  - **`source_root`:** a pasta absoluta que vira o namespace do projeto
    (`<projeto>/src` ou `<projeto>`).
  - **`source_dirs`:** devolve as pastas relativas ao projeto (por exemplo
    `src/utils`).
  - **`test_folder(kind)`:** é o `folder(kind)` sem o `src/` do começo,
    porque o `test/` espelha o `src/` sem repetir o nome.
- **Loader:** faz `push_dir(source_root, namespace:)` no lugar da pasta do
  projeto. No layout `src`, `config/`, `db/` e `test/` ficam fora sem
  depender de `RESERVED_DIRS`.
- **Layout misto:** um projeto com `src/` e uma pasta padrão de código com
  `.rb` no topo levanta `Boto::MixedLayoutError`, em `Boto::Layout.check!`
  (que o CLI já chama em `Command#solution`) e no boot.
- **Raiz da solution e projeto padrão:**
  - **Raiz:** o `Runner` procura a raiz subindo a partir da pasta atual
    (`Workspace::SolutionRoot`). Os comandos recebem `cwd:` = raiz e
    `invoked_from:` = a pasta original.
  - **Comandos que criam algo novo:** `new` e `plugin` recebem a pasta
    original como `cwd`.
  - **Projeto padrão:** `Command#default_project` segue a ordem projeto da
    pasta original > `BOTO_PROJECT`.
- **Caminhos dos argumentos:** o `-o` do `openapi` e o `--out` do
  `deploy prepare` são resolvidos a partir de `invoked_from`.
- **Repasse do `exe/boto`:**
  - **Quando repassa:** com uma raiz achada e um `<raiz>/bin/boto`
    executável, faz `exec` dele.
  - **Sem laço:** antes do `exec`, define `BOTO_DISPATCHED=1`. O `bin/boto`
    da raiz carrega o mesmo `exe/boto`, que vê a variável e não repassa de
    novo.
  - **Onde fica a lógica:** em `Boto::CLI::Dispatch`, com o `exec` injetado.

## Tasks

### 1. Layout `src` no `ProjectLayout`

- **Objetivo:** o `ProjectLayout` conhece os dois layouts e recusa o
  misto.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/solution/project_layout.rb`:
    - `src?`, `source_root` e `test_folder(kind)`;
    - `folder(kind)` com o prefixo `src/` nas pastas padrão do layout
      `src`;
    - `source_dirs` relativo ao projeto;
    - `mixed_folders`, que lista as pastas padrão de código com `.rb` no
      topo quando há `src/`.
  - `gems/boto-rb/lib/boto/solution/layout.rb`: `check!` levanta
    `MixedLayoutError` (arquivo novo
    `gems/boto-rb/lib/boto/solution/mixed_layout_error.rb`, no mesmo molde do
    `LegacyLayoutError`, com a mensagem que manda mover a pasta para `src/`).
  - `gems/boto-rb-cli/lib/boto/cli/runner.rb`: `MixedLayoutError` na lista
    do `rescue`.
- **Testes** (`gems/boto-rb/test/boto/solution/project_layout_test.rb` e
  `layout_test.rb`):
  - layout plano igual ao de hoje;
  - com `src/`:
    - `folder(:models)` é `src/models`;
    - `folder(:migrations)` é `db/migrations`;
    - `paths:` vence;
    - `source_root`;
    - `source_dirs` (com `src/utils`);
    - `test_folder(:models)` é `models`;
  - spa com `src/` continua plano;
  - layout misto recusado.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb && timeout 300 bundle exec rake test`.

### 2. Loader e isolamento com `src/`

- **Objetivo:** um projeto com `src/` carrega com os mesmos namespaces, e o
  `boto check` acha violações dentro de `src/`.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/solution/project_loader.rb` (`push_dirs` usa
    `@layout.source_root`);
  - `gems/boto-rb/lib/boto/solution/isolation.rb` (varre os `source_dirs`
    relativos ao projeto).
- **Testes:**
  - `project_loader_test.rb`:
    - `src/models/order.rb` vira `Pedidos::Order`;
    - `src/endpoints/users/show.rb` vira `Pedidos::Users::Show`;
    - `src/utils/money.rb` vira `Pedidos::Utils::Money`;
    - `src/middlewares/x.rb` vira `Pedidos::Middlewares::X`;
    - `config/` não é carregado.
  - `isolation_test.rb`: uma violação em `src/operations` é apontada.
  - O layout plano continua verde.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb && timeout 300 bundle exec rake test`.

### 3. Geradores e avisos do CLI com `src/`

- **Objetivo:** `boto g` escreve em `src/` e o teste em `test/<kind>/`, e
  os avisos entendem o `src/`.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/generators/blueprint.rb` e
    `repository_blueprint.rb`: o caminho do teste usa `test_folder`.
  - `generators/endpoint_builder.rb`: a mensagem do schema que falta usa
    `layout.folder(:schemas)` em vez de `"schemas/"` fixo.
  - `warnings/loaded_folders.rb`: no layout `src`, compara as filhas de
    `src/`.
  - `workspace/project_folder.rb`: conferir que `clashing_path` funciona com
    `src/`.
- **Testes:**
  - `test/boto/cli/commands/generate/` (um caso por tipo num projeto com
    `src/`):
    - model, schema, endpoint, operation e repository;
    - o arquivo vai para `src/...` e o teste para `test/...`.
  - `test/boto/cli/warnings/loaded_folders_test.rb` (`src/utils` avisado);
  - `test/boto/cli/workspace/project_folder_test.rb`.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb-cli && timeout 300 bundle exec rake test`.

### 4. Templates em `src/` e `boto add` sem `bin/` de projeto

- **Objetivo:** `boto add webapi` e `library` geram o código em `src/`, e
  nenhum `boto add` gera `bin/` no projeto.
- **Arquivos:**
  - **Templates webapi e library:** mover os `.keep` de
    `gems/boto-rb-cli/templates/webapi/{endpoints,models,operations,schemas}`
    e de `templates/library/{models,operations,schemas}` para
    `<template>/src/...`.
  - **Arquivos a apagar:** `templates/project/bin/{boto,console}.erb` e
    `templates/spa/bin/{boto,console}.erb`.
  - **Quem gerava o `bin/`:** `gemfiles/project_gemfile_setup.rb` passa a
    gerar só o `Gemfile`.
  - **Mensagens que citam o `bin/boto` do projeto:**
    `generators/model_blueprint.rb` e `generators/blueprint_builder.rb`
    passam a citar `boto`.
  - **`templates/solution/AGENTS.md.erb`:** pastas em `src/` e `boto` de
    qualquer pasta.
- **Testes** (`test/boto/cli/commands/add/`):
  - webapi e library com `src/...` e sem `bin/`;
  - spa sem `bin/`;
  - gateway sem `bin/`;
  - um projeto webapi gerado passa no `boto check`.
- **Depende de:** 2 e 3 (o projeto gerado precisa carregar).
- **Comando:** `cd gems/boto-rb-cli && timeout 300 bundle exec rake test`.

### 5. Raiz da solution e projeto pela pasta

- **Objetivo:** o CLI roda de qualquer subpasta da solution.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/workspace/solution_root.rb` (novo):
    - `find(start)` sobe até achar um `Botofile` ou devolve `nil`;
    - `project_for(projects, root:, dir:)` acha o projeto cuja pasta
      contém `dir`.
  - **`runner.rb`:**
    - calcula a raiz;
    - passa `cwd:` = raiz e `invoked_from:` = pasta original;
    - `new` e `plugin` recebem a pasta original como `cwd`.
  - **`command.rb`:**
    - `invoked_from:` no construtor (padrão `cwd`);
    - `default_project` usa a pasta original e depois o `BOTO_PROJECT`;
    - a mensagem do `solution` vira `Botofile not found in <cwd> or its
      parents`.
  - **`commands/openapi.rb` e `deployment/preparation.rb`:** `-o` e
    `--out` resolvidos a partir de `invoked_from`.
  - **`commands/ref.rb`:** usa `solution` em vez de ler o Botofile à mão.
  - **`commands/run.rb`:** a primeira linha mostra a raiz quando
    `invoked_from` é diferente dela.
  - **Construtores com `cwd:` explícito:** os comandos que repassam
    `invoked_from:`.
- **Testes:**
  - `test/boto/cli/workspace/solution_root_test.rb`;
  - `runner_test.rb`:
    - `boto check` de `apps/orders/endpoints` acha a raiz;
    - `boto test` de `apps/orders` usa `orders`;
    - pasta explícita vence;
    - pasta vence `BOTO_PROJECT`;
    - fora de uma solution, a mensagem nova;
  - `boto openapi orders -o x.json` de `apps/orders` escreve
    `apps/orders/x.json`.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-cli && timeout 300 bundle exec rake test`.

### 6. `exe/boto` repassa ao `bin/boto` da raiz

- **Objetivo:** o `boto` instalado como gem usa o bundle da solution.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/dispatch.rb` (novo): `call(dir:, env:,
    argv:)` devolve sem fazer nada fora de uma solution, com
    `BOTO_DISPATCHED` definido ou sem `<raiz>/bin/boto` executável. No caso
    contrário, define a variável e chama `exec.call(bin, *argv)`.
  - `gems/boto-rb-cli/exe/boto`: chama o `Dispatch` antes do `Runner`.
- **Testes:** `test/boto/cli/dispatch_test.rb`, com o `exec` falso:
  - repassa;
  - não repassa com a variável;
  - não repassa sem o `bin/boto` ou fora da solution.
- **Depende de:** 5.
- **Comando:** `cd gems/boto-rb-cli && timeout 300 bundle exec rake test`.

### 7. Aviso do `Gemfile.lock` dentro de um projeto

- **Objetivo:** o `boto check` avisa sobre `apps/<p>/Gemfile.lock`, sem
  falhar.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/warnings/project_lockfile.rb` (novo, no
    molde do `DatabaseOutsideHttp`);
  - `commands/check.rb` (`warn_project_lockfile`).
- **Testes:**
  - `test/boto/cli/warnings/project_lockfile_test.rb`;
  - um caso em `test/boto/cli/commands/check/warnings_test.rb`.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-cli && timeout 300 bundle exec rake test`.

### 8. Site, tutorial e CHANGELOG (eu, sem subagente)

- **CHANGELOG:** em `Unreleased`.
- **Site, nas duas línguas:**
  - `guide/solutions.md`: estrutura do projeto e `boto` de qualquer pasta;
  - páginas do guia com caminhos `endpoints/` etc.;
  - `reference/cli.md`: raiz, ordem do projeto padrão e o aviso novo do
    `check`.
- **Tutorial:**
  - rodar de novo com as gems locais, mostrando um comando dentro de
    `apps/sales`;
  - atualizar `site/_tutorial/` e `getting-started/`;
  - rodar a prova do site.
- **Depende de:** 1 a 7.

## Ordem

- **Em paralelo:** 1, 5 e 7.
- **Depois de 1:** 2 e 3, em paralelo.
- **Depois de 5:** 6.
- **Depois de 2 e 3:** 4.
- **Por último:** 8, a suíte completa (com e sem YJIT), o fechamento e o
  `sync-claude-context`.
