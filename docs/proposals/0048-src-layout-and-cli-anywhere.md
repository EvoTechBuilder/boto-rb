# 0048: código em `src/` e `boto` de qualquer pasta da solution

Status: implementada

## Problema

- **Topo do projeto cheio:** um webapi tem 12 itens no topo (`bin/`,
  `config/`, `db/`, `endpoints/`, `models/`, `operations/`, `repositories/`,
  `schemas/`, `test/`, `Dockerfile`, `Gemfile` e, por engano, um
  `Gemfile.lock`). O código se mistura com configuração, banco, testes e
  build.
- **Mudar de pasta para usar o CLI:** o `boto` só funciona na pasta do
  `Botofile` (`Command#solution` levanta `Botofile not found in <cwd>`).
  Dentro de `apps/sales`, só o `bin/boto` do projeto funciona, e cada projeto
  carrega um `bin/` só para isso.
- **`Gemfile.lock` dentro do projeto:** um `bundle` rodado em `apps/sales`
  cria um lock que a solution nunca lê. Nada avisa.

## API pública

### 1. Código em `src/`

O `boto add` passa a gerar:

```
apps/sales/
├── src/
│   ├── endpoints/
│   ├── models/
│   ├── operations/
│   ├── repositories/
│   └── schemas/
├── config/
├── db/
├── test/
├── Dockerfile
└── Gemfile
```

- **Namespaces iguais:** `src/` é a raiz do namespace.
  `src/models/order.rb` continua `Sales::Order`;
  `src/endpoints/products/index.rb` continua `Sales::Products::Index`;
  `src/utils/money.rb` vira `Sales::Utils::Money`.
- **Fora do `src/` nada é carregado:** `config/`, `db/` e `test/` ficam
  onde estão. `db/migrations` não muda.
- **`test/` espelha o `src/`:** `test/models/order_test.rb`, sem o `src/` no
  caminho.
- **Library:** `libs/catalog/src/{models,operations,schemas}`.
- **spa:** já usa `src/`; nada muda.
- **`paths:` no Botofile:** continua relativo à pasta do projeto, então um
  projeto com `src/` escreve `paths: { models: "src/domain/models" }`.

**Detecção:** um projeto com a pasta `src/` usa o layout `src`; sem ela,
segue o layout plano de hoje, sem aviso. Um projeto com `src/` e uma pasta
de código no topo (por exemplo `src/` e `endpoints/`) falha no boot e no
`boto check`, com a mensagem que manda mover a pasta para `src/`. Isso evita
dois lugares para a mesma coisa.

### 2. `boto` de qualquer pasta da solution

```bash
cd apps/sales
boto test            # testa o sales
boto g model sales Invoice "number:string"
boto run             # sobe só o sales
cd ../..
boto run             # sobe a solution inteira
```

- **Raiz:** o CLI procura o `Botofile` na pasta atual e nas de cima e roda
  a partir dela. Fora de uma solution, o erro muda para
  `Botofile not found in <cwd> or its parents`.
- **Projeto padrão pela pasta:** dentro da pasta de um projeto (ou de uma
  subpasta dele), esse é o projeto padrão dos comandos que já aceitam
  `BOTO_PROJECT` (`run`, `test`, `check`, `openapi`, `db`, `generate`,
  `console`, `deploy prepare`).
- **Ordem:** projeto explícito no comando > pasta atual > `BOTO_PROJECT`.
  A pasta vence a variável porque é o contexto mais específico. Na raiz
  ou em `libs/`, vale a regra de hoje.
- **Caminhos nos argumentos:** caminhos relativos (`boto openapi -o
  openapi.json`) são resolvidos a partir da pasta onde o comando foi
  digitado, não da raiz.
- **`boto` global e o bundle da solution:** o executável da gem, quando
  acha uma solution com `bin/boto` na raiz, faz `exec` desse `bin/boto`
  (que carrega o `Gemfile.lock` da solution), passando a pasta original.
  Assim o `boto` instalado com `gem install` e o `bin/boto` da raiz rodam
  a mesma versão do framework.
- **Sem `bin/` no projeto:** o `boto add` deixa de gerar `bin/boto` e
  `bin/console` no projeto. Os que já existem continuam funcionando.

### 3. `boto bundle` sempre para a solution inteira

```bash
cd apps/sales
# muda apps/sales/Gemfile
boto bundle          # regenera o Gemfile.projects e roda o bundle na raiz
```

O `boto bundle` já junta os Gemfiles de todos os projetos e roda o
`bundle` na raiz. Com a busca da raiz (item 2), isso vale de qualquer pasta:
nunca cria um lock dentro do projeto.

### 4. Aviso do `Gemfile.lock` no projeto

```
$ boto check
[boto] sales: apps/sales/Gemfile.lock is never read: the solution has a single Gemfile.lock at the root; delete it and run boto bundle
```

Só avisa, sem falhar.

## Estrutura

- **`boto-rb`:**
  - `Boto::ProjectLayout`: `source_root` (`src` quando a pasta existe, `.`
    quando não). As pastas padrão (`DEFAULT_PATHS`, exceto `migrations`)
    passam a ser relativas a ele; `source_dirs` lista só as filhas do
    `source_root`; checagem do layout misto.
  - `Boto::Project::RESERVED_DIRS` não muda (vale no layout plano).
- **`boto-rb-cli`:**
  - `Boto::CLI::Workspace::Root` (pasta `workspace/` já existe): acha a raiz
    subindo as pastas e o projeto que contém a pasta atual.
  - `Runner`/`Command`: `root` (onde está o `Botofile`) separado de
    `invoked_from` (a pasta original, para caminhos dos argumentos);
    `default_project` com a ordem do item 2.
  - `exe/boto`: o `exec` do `bin/boto` da raiz.
  - Templates `webapi` e `library`: arquivos de código em `src/`; sem
    `bin/` de projeto.
  - Geradores (`boto g`), `boto db`, reload e `boto check` já perguntam ao
    `ProjectLayout`; só os testes mudam.
  - `Checks::StrayLockfile` (ou o nome que seguir os checks de hoje) no
    `boto check`.
- **Site:** guia de solutions e projetos, estrutura de pastas, CLI, e o
  tutorial rodado de novo (os capítulos passam a usar `src/` e mostram um
  comando rodado dentro de `apps/sales`).

## Fase do roadmap

Fase 4, antes do beta num serviço real: muda a forma de todo projeto novo, e
é melhor mudar antes da 1.0.

## Performance

- **Boot:** um `File.directory?` a mais por projeto; a busca da raiz sobe
  no máximo até `/`, só no CLI.
- **Por request:** nada.

## Segurança

- A busca do `Botofile` para na primeira encontrada, subindo. Um `Botofile`
  numa pasta acima (por exemplo em `$HOME`) seria usado se a pessoa rodar
  `boto` fora de uma solution. Para isso ficar visível, o `boto run`
  mostra a raiz usada na primeira linha; os outros comandos não, para não
  poluir a saída.
- O `exec` do `bin/boto` só acontece com o arquivo dentro da raiz achada e
  executável; nenhum caminho vem do ambiente.

## Compatibilidade

- **Minor, sem quebra:** o layout plano continua suportado e sem aviso; os
  `bin/` de projeto existentes continuam funcionando.
- **Mudança visível:** dentro da pasta de um projeto, `boto run` sem
  argumento sobe só esse projeto (antes falhava por não achar o
  `Botofile`). Na raiz, nada muda.
- **CHANGELOG:** layout `src/` nos projetos novos, `boto` de qualquer pasta
  da solution, ordem do projeto padrão, `boto add` sem `bin/` de projeto,
  aviso do `Gemfile.lock` no `boto check`.

## Testes planejados

- `ProjectLayout`: layout plano, layout `src`, `paths:` dentro de `src/`,
  layout misto recusado, pastas extras dentro de `src/`.
- Loader: mesmo namespace nos dois layouts; reload com `src/`.
- `Workspace::Root`: raiz na pasta atual, numa pasta acima, fora de uma
  solution; projeto da pasta atual e de uma subpasta; pasta em `libs/` sem
  projeto.
- `Command`: ordem explícito > pasta > `BOTO_PROJECT`; caminho relativo do
  `-o` a partir da pasta original.
- `exe/boto`: `exec` do `bin/boto` da raiz (com o executor injetado).
- `boto add webapi` e `library`: arquivos em `src/`, sem `bin/`.
- `boto g`, `boto db migrate` e `boto check` num projeto com `src/`.
- `boto bundle` chamado de `apps/sales` roda na raiz.
- `boto check` avisa sobre `apps/sales/Gemfile.lock`.

## Alternativas descartadas

- **`app/http/...`, `domain/`, `infrastructure/`:** lembra o Rails e a
  arquitetura em camadas, e põe camadas onde o Boto já separa por tipo.
- **Organização por feature (`products/`, `orders/`):** a descoberta deixa
  de ser pela pasta, e um model compartilhado não tem casa óbvia.
- **Opção `layout: :src` no Botofile:** a pasta `src/` já diz isso; uma
  opção seria um segundo lugar para a mesma informação.
- **Depreciar o layout plano agora:** obrigaria toda solution existente a
  migrar sem ganho de comportamento; dá para decidir depois da 1.0.
- **Deixar o `bin/` do projeto e só documentar:** não resolve o topo cheio
  nem o `boto` fora dele.

## Desvios na implementação

- O boot também levanta `Boto::MixedLayoutError`: o `Boto::Layout.check!`
  já roda no `Boot#load`, além do `Command#solution`.
- O layout misto só olha as pastas padrão de código no topo do projeto
  (`endpoints/`, `models/`...), não as pastas de `paths:`.
- `ProjectLayout#test_folder` tira o `src/` também de uma pasta de `paths:`
  (`src/domain/models` é testada em `test/domain/models`).
- O `bin/boto` da raiz das solutions novas define `BOTO_DISPATCHED`: sem
  isso, um `bin/boto` rodado direto carregaria o `exe/boto`, que repassaria
  de volta ao mesmo script uma vez.
- O `boto new` e o `boto plugin new` continuam na pasta digitada
  (`USES_INVOKED_DIR`), e o `--affected` do `boto test` segue comparando
  caminhos a partir da raiz.
- A mensagem de tipo desconhecido do `boto g` deixou de citar `schemas/`
  ("the name of a schema of the project").
