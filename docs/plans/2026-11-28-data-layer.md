# Camada de dados (proposta 0025)

Status: **em andamento** (tabelas sem id)

## Objetivo

Entregar a 0025: tipos novos, `ids` e `database` no Botofile, `Boto::Model`
com validação e relacionamentos, `Boto::Migration` com catálogo de tipos e
plano validado, `config/database.yml` com o `:database` automático,
Repository com `includes:`, e os geradores (`boto new --database`,
`boto add`, `boto g model`).

## Fora de escopo

- `has_one`, muitos-para-muitos e `boto g resource`.
- Relacionamento entre projetos.
- Tornar o `app.use :database, url:` um erro (só aviso nesta versão).

## Ordem e paralelismo

```
1 ─┬─ 3 ── 4 ─┬─ 8 ─┐
2 ─┼─ 5 ── 6  │     ├─ 10
   └─ 7 ── 9 ─┴─────┘
```

- 1, 2 e 11 em paralelo; depois 3, 5 e 7 em paralelo; 4 depois de 3; 6 depois
  de 5; 8 depois de 4 e 5; 9 depois de 7; 10 por último.

## Task 1: tipos `Boto::Uuid`, `BigDecimal` e json (core)

- **Arquivos:** `gems/boto-rb/lib/boto/types/uuid.rb` (`Boto::Uuid`),
  `types/scalar.rb` e `types/coercion.rb` (BigDecimal, Uuid), um tipo json
  (`Hash`/`Array`), o OpenAPI dos três (`format: uuid`, decimal como string
  com `format: decimal`), testes de params, schema e OpenAPI.
- **Testes:** uuid válido/inválido/maiúsculo normalizado, `422` no endpoint;
  BigDecimal de string e número; json; OpenAPI.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

## Task 2: `ids`, `database` e bloco do projeto no Botofile (core)

- **Arquivos:** `solution/botofile.rb`, `solution/project.rb`, `solution.rb`:
  `ids :integer | :uuid_v7 | :uuid_v4`, `database :postgres | :sqlite |
  :mysql` na solution e dentro de `project "x", ... do ... end`, com
  `generators tests:` também no bloco; `Project#ids` e `Project#database`
  resolvidos (projeto > solution > padrão `:integer`/`:postgres`); erros com
  a linha.
- **Testes:** padrões, solution, bloco, precedência, valores inválidos,
  repetição, forma antiga `generators:` na linha.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

## Task 3: `Boto::Model` (core)

- **Arquivos:** `gems/boto-rb/lib/boto/model.rb`, `model/compiler.rb`:
  `field` (mesma assinatura do schema, mais `precision:`, `scale:`,
  `text:`), `timestamps false`, `compile!(ids:)` gerando `initialize`
  estrito (sem conversão, `Invalid` com todos os erros), leitores, `with`,
  `==`/`eql?`/`hash`, `to_h`, `deconstruct_keys`, `inspect`, `freeze`; `id`
  e timestamps implícitos; herança proibida; nomes reservados; `field`
  depois de compilado é erro.
- **Testes:** cada tipo e restrição, opcionais, campos implícitos com
  integer e uuid, semântica de valor, erros de declaração.
- **Dependências:** Task 1.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

## Task 4: relacionamentos e compilação no boot (core)

- **Arquivos:** `model/association.rb`: `belongs_to :x` (`x_id`
  obrigatório, `required: false`, `model:`, `key:`) e `has_many :xs`,
  resolvidos por convenção no namespace do projeto; `NotLoadedError`; o
  `Boot` compila os models do projeto depois do eager load com o `ids` do
  projeto e resolve as associações (classe ausente, `has_many` sem o
  `belongs_to` correspondente são erros).
- **Testes:** convenção, `model:`/`key:`, ciclo entre arquivos, erros de
  resolução, `NotLoadedError`, valor carregado passado no `new`.
- **Dependências:** Tasks 2 e 3.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

## Task 5: catálogo de tipos e `Boto::Migration` (boto-rb-data)

- **Arquivos:** `database/type_catalog.rb` (tipo -> Sequel por adaptador,
  opções válidas por tipo, obrigatórias), `migration.rb`
  (`Boto::Migration.define`, `create_table` com id pelo `ids` e
  timestamps, `alter_table` com `add`/`index`/`drop`, `references`,
  `up`/`down`, `execute`, `native`), integração no `database/migrator.rb`
  junto do `Sequel.migration`.
- **Testes:** cada tipo em SQLite (e o SQL gerado para Postgres e MySQL com
  o mock do Sequel), id e timestamps, rollback automático, `up`/`down`,
  migrations antigas e novas juntas.
- **Dependências:** Task 2.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

## Task 6: plano validado antes de executar (boto-rb-data)

- **Arquivos:** `migration/plan.rb` e o migrator: monta as pendentes,
  confere tipos, opções (com sugestão de nome), nomes, tabelas/colunas
  existentes, tipos das FKs e reversibilidade; erros com arquivo e linha;
  nada roda se houver erro.
- **Testes:** cada erro, nenhum SQL executado com erro, plano válido roda.
- **Dependências:** Task 5.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

## Task 7: `config/database.yml` e `:database` automático

- **Arquivos:** core: registro de plugins automáticos (descobertos como os
  templates, `boto/auto_plugins/*.rb` nas gems) consultado pelo
  `Boot#configuration`; data: `database/config_file.rb` (ERB com o `env`
  do projeto, ambientes, `url`/`pool` ou campos separados, validação),
  `boto/auto_plugins/database.rb`, o plugin lendo o arquivo, aviso de
  obsoleto no `url:`, `boto db` (CLI `support/database_tasks.rb`) lendo o
  arquivo.
- **Testes:** liga com o arquivo e sem `app.use`, não liga sem ele, ERB com
  o env do projeto, erros do arquivo, aviso do `url:`, `boto db`.
- **Dependências:** Task 2.
- **Comando:** suítes do `boto-rb`, `boto-rb-data` e `boto-rb-cli`.

## Task 8: Repository com `Boto::Model` (boto-rb-data)

- **Arquivos:** `repository.rb`, `repository/reading.rb`,
  `repository/writing.rb`, `repository/including.rb`,
  `database/entity_mapper.rb`: `entity` aceita `Boto::Model` (e `Data`
  como hoje); leitura valida; `create` gera id (v7/v4/autoincremento) e
  timestamps, aceita `category:`; `update` atualiza `updated_at`;
  `includes:` em `find`, `find!`, `all`, `where`, `find_by_*` com uma
  consulta por associação; conferência de colunas, tipos (catálogo) e FKs.
- **Testes:** cada método com e sem `includes:` (contando consultas), ids,
  timestamps, validação na leitura, conferências, `Data` como hoje.
- **Dependências:** Tasks 4 e 5.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`; benchmark
  `db_repository`.

## Task 9: `boto new --database` e `boto add`

- **Arquivos:** CLI `commands/new.rb` (`--database`, padrão sqlite; gem e
  driver no Gemfile; `database :x` no Botofile), `commands/add.rb`
  (`config/database.yml` nos templates HTTP pelo driver do projeto; linhas
  da gem/driver no Gemfile quando faltam), templates de `database.yml` por
  driver.
- **Testes:** os três drivers, padrão sqlite, Gemfile já completo, aviso
  de `bundle install`.
- **Dependências:** Task 7.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

## Task 10: `boto g model` e `boto g migration`

- **Arquivos:** CLI `support/model_blueprint.rb`, `field_spec.rb`
  (`{n}`, `{p,s}`, `references`, `text`, `uuid`, `json`), templates de
  model, repository e migration; `boto g migration` com
  `Boto::Migration.define`; `:id` do endpoint seguindo a PK do model.
- **Testes:** os três arquivos, sem a gem (só o model e o aviso),
  `references` sem o alvo, opções `--skip-*`/`--force`, teste gerado do
  model validando cada campo.
- **Dependências:** Tasks 3, 4, 5, 8 e 9.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

## Task 11: `PORT` do processo num serviço sozinho (CLI)

- **Arquivos:** `commands/run.rb` e `support/port_plan.rb`: com um único
  projeto servido (nomeado e sem gateway), a precedência é `--port`
  explícito, `PORT` do processo, `PORT` do `.env` do projeto e 3000; com
  vários projetos ou gateway, nada muda. O `--port` precisa saber se foi
  passado (hoje o padrão é 3000).
- **Testes:** cada nível da precedência, `--port` vencendo, vários projetos
  e gateway ignorando a `PORT` do processo, `app.env` com a porta real.
- **Dependências:** nenhuma. Roda em paralelo com as Tasks 1 e 2.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

## Task 12: `id false` no `Boto::Model` (core)

- `id false` na DSL, `Boto::Model.id?`, sem o campo implícito; `with`,
  igualdade e `inspect` sem id. Testes no core.
- **Dependências:** nenhuma.

## Task 13: migrations e Repository sem id (boto-rb-data)

- `create_table ..., id: false`, `t.primary_key [...]` (também no plano
  validado); Repository de model sem id: `find`/`find!`/`update`/`delete`
  com erro claro, `delete_where(**filtros)` em todo repository (exige
  filtro), `create` sem gerar id, conferência no boot sem coluna `id`.
- **Dependências:** Task 12.

## Task 14: `boto g model --no-id --no-timestamps` (CLI)

- O model gerado com `id false`/`timestamps false`, a migration com
  `id: false`/`timestamps: false`, o teste do model sem id.
- **Dependências:** nenhuma (roda junto da Task 12).

## Fechamento (eu)

- CHANGELOG, README (banco de dados, models, migrations, Botofile) e
  CLAUDE.md.
- Suítes com e sem YJIT; benchmark comparando com a 0.19.0.
- De ponta a ponta com SQLite e Postgres: `boto new`, `boto add`,
  `boto g model` de `category` e `product`, `boto db migrate`, endpoints com
  `includes:`, `/health/ready`.
