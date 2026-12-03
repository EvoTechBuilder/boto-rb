# Plano: geradores entre projetos e banco fora da library

Status: aprovado, em execução

Proposta aprovada: [0046](../proposals/0046-generators-across-projects.md).

## Objetivo

Os geradores e o `boto db` passam a respeitar que só os projetos HTTP têm
banco, e passam a enxergar os projetos referenciados:

- `--model` no repository;
- migration com campos;
- `references` nas refs;
- avisos no `boto db` e no `boto check`;
- saída sem buffer no `boto run` e no `boto deploy`.

## Fora de escopo

- `--model` gerar a migration sozinho;
- `references` para projeto não referenciado;
- migrations que não sejam `create_<tabela>` (como `add_x_to_y`);
- o tutorial, que roda de novo no plano do site.

## Regras para todas as tasks

- Código em inglês, `# frozen_string_literal: true`, Zeitwerk (sem
  `require` de código da própria gem) e Minitest no estilo da gem.
- Arquivo de código com até ~250 linhas, teste com até ~400.
- Mensagens de erro e de nota exatamente como na proposta.
- Comando de teste, de `gems/boto-rb-cli`:
  `timeout 300 bundle exec rake test`, com e sem `RUBY_YJIT_ENABLE=1`.
- Sem `git reset`, `git stash` ou `git checkout`, e o subagente não faz
  commit.
- Os testes de `generate` ficam em `test/boto/cli/commands/generate/`, e os
  helpers em `test/support/`.

## Tasks

### 1. Model fora de projeto HTTP

- **Arquivos:**
  - `lib/boto/cli/generators/model_builder.rb`: `database_gem?` falso
    quando `!Boto::Templates.http?(template)`;
  - `model_blueprint.rb`: a nota da proposta no lugar do
    `SKIPPED_DATABASE` quando o motivo é o template;
  - `test/boto/cli/commands/generate/model_test.rb`.
- **Testes:**
  - library com `boto-rb-data` no Gemfile: só model e teste, mais a nota;
  - library sem a gem: a mesma nota;
  - webapi: como hoje.
- **Dependências:** nenhuma.

### 2. Migration com campos

- **Arquivos:**
  - `generators/blueprint_builder.rb`: tirar `migration` de
    `NO_FIELD_KINDS`; com campos, passar `table` (de `create_<tabela>` ou
    de `--table`) e `columns`;
  - `migration_blueprint.rb`;
  - a ajuda do `generate`;
  - `test/boto/cli/commands/generate/migration_test.rb`.
- **Testes:**
  - `create_products` com campos gera `create_table :products` com as
    colunas;
  - `--table`;
  - nome inválido com campos dá o erro da proposta;
  - sem campos, como hoje;
  - `references` sem model local vira coluna `_id` com índice.
- **Dependências:** nenhuma.

### 3. `boto db` e `boto check` sobre banco fora de HTTP

- **Arquivos:**
  - `lib/boto/cli/commands/db.rb`: a nota no `err` para cada projeto não
    HTTP com arquivos em `db/migrations`, e a mensagem nova quando o
    projeto citado não é HTTP;
  - `lib/boto/cli/warnings/database_outside_http.rb`, registrado como os
    outros avisos;
  - `test/boto/cli/commands/db_test.rb` e
    `test/boto/cli/warnings/database_outside_http_test.rb`.
- **Testes:**
  - `status` com uma migration numa library mostra a nota e segue;
  - `migrate catalog` (library) falha com a mensagem nova;
  - `check` avisa sobre `db/migrations` e `config/database.yml` num
    projeto não HTTP, sem falhar.
- **Dependências:** nenhuma.

### 4. Saída sem buffer

- **Arquivos:**
  - `lib/boto/cli/commands/run.rb` e `deploy.rb`: `out.sync = true` se
    `out.respond_to?(:sync=)`, antes de subir o servidor;
  - os testes de `run` e `deploy` com um `StringIO` (o servidor já é
    injetado).
- **Benchmark:** `hello_telemetry` antes e depois, pela skill
  `benchmark`. Quem roda sou eu, não o subagente.
- **Dependências:** nenhuma.

### 5. `--model` no repository

- **Arquivos:**
  - `generators/blueprint_builder.rb` e `repository_blueprint.rb`;
  - `commands/generate.rb` (opção e ajuda);
  - `test/boto/cli/commands/generate/repository_test.rb`.
- **Comportamento:**
  - resolve `<projeto>/<model>` contra o próprio projeto ou uma ref, com
    os erros da proposta;
  - `entity` com a constante do model de lá;
  - a tabela vem do model, ou do `--table`.
- **Testes:** ref válida, projeto não referenciado, model inexistente e
  `--table`.
- **Dependências:** 2 (mesmo `blueprint_builder.rb`).

### 6. `references` nas refs

- **Arquivos:**
  - `generators/model_checker.rb` (recebe as pastas das refs, na ordem do
    Botofile);
  - `model_field.rb` (`belongs_to ..., model: "Ref::Name"`, forma
    `ref/name:references`);
  - `model_builder.rb` (passa as refs);
  - o gerador de migration (FK só quando uma migration do projeto cria a
    tabela; senão, índice e aviso);
  - `test/boto/cli/commands/generate/model_test.rb` ou um arquivo novo
    `model_references_test.rb`.
- **Testes:** local, numa ref, ambíguo, explícito, e com e sem a tabela
  local.
- **Dependências:** 1 e 5.

### 7. Fechamento

- `CHANGELOG.md` (`Added` e `Fixed`, como na proposta).
- `README.md`: na seção "Gerando código" e em "Banco de dados", o `--model`,
  a migration com campos e a regra da library (o site herda daqui, nas
  tasks de conteúdo).
- A proposta marcada como implementada e o plano como concluído.
- A skill `sync-claude-context`: no CLAUDE.md, "library" e `boto generate`.
- **Dependências:** todas.

## Ordem de execução

```
1 ─┐
2 ─┼─ 5 ─ 6 ─ 7
3 ─┤
4 ─┘
```

As tasks 1 a 4 rodam em paralelo, sem arquivo em comum. Um commit por task.
