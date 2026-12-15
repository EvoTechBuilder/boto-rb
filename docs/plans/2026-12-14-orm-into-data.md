# Plano: a `boto-rb-orm` dentro da `boto-rb-data`

Proposta: [0071](../proposals/0071-boto-rb-orm.md), emenda de 2026-12-14.

Status: **concluído** (2026-12-14). A camada `Boto::Orm` vive em `gems/boto-rb-data/lib/boto/orm/`; a `boto-rb-orm` nunca chegou ao RubyGems. Desvios: o gemspec da `boto-rb-data` também declara o `zeitwerk`, que vinha da orm; os locks dos exemplos foram editados à mão (o `bundle lock` pedia uma plataforma que eles não têm), e o checksum da `boto-rb-data` neles é regravado no release.

## Objetivo

Mover o código e os testes da `boto-rb-orm` para a `boto-rb-data`, com o
mesmo namespace `Boto::Orm`, e apagar a gem, antes da tag `v3.0.0`. A API
não muda; só o `require "boto/orm"` isolado deixa de existir.

## Fora de escopo

- Mudar qualquer comportamento ou nome de `Boto::Orm`.
- Reescrever a história nos documentos antigos (`docs/plans/2026-12-11-*`,
  `docs/proposals/0070`, `benchmarks/results/2026-12-11-orm.md`): eles
  registram o que foi feito na época e ficam como estão.
- O plano do OIDC (`2026-12-14-oidc.md`), que não cita a `boto-rb-orm`.

## Fatos do código que o plano segue

- `gems/boto-rb-orm/lib/boto/orm.rb` define `Boto::Orm.connect` e monta um
  loader Zeitwerk próprio (`for_gem_extension(Boto)`, com
  `do_not_eager_load` de `orm/adapters`, porque cada adapter carrega o
  driver no topo). A `boto-rb-data` tem o dela em
  `gems/boto-rb-data/lib/boto/database.rb`, também `for_gem_extension(Boto)`
  sobre a mesma pasta `lib/boto`: depois da mudança, os dois não podem
  coexistir (dois loaders na mesma raiz). Fica um só, o do `database.rb`,
  com o `do_not_eager_load` dos adapters; o `orm.rb` vira um arquivo comum
  gerenciado por ele.
- `Boto::Orm::VERSION` (`orm/version.rb`) só é usado no gemspec da orm e no
  `loader_test.rb`: sai.
- O `loader_test.rb` da orm confere que `require "boto/orm"` não carrega o
  core. Com a mudança, a regra "`Boto::Orm` não usa o core nem o
  Repository" vira um teste que varre `lib/boto/orm/**` e falha com uma
  constante `Boto::` fora de `Boto::Orm` (ou do Ruby).
- Os testes da orm usam `test/support/` com `allocations.rb`,
  `adapter_contract.rb`, `ddl_contract.rb`, `ddl_generator_contract.rb`,
  `dialect_contract.rb` e mais dois; a `boto-rb-data` tem `memory_pool.rb`,
  `sql_capture.rb`, `schema_probe.rb` e `file_pool.rb` (nomes sem conflito).
  O `OrmTestHelper` (`sqlite_url`, `postgres_url_or_skip`) e o
  `AllocationHelper` entram no `test_helper.rb` da `boto-rb-data`.
- Fora das gems citam a `boto-rb-orm`: `Gemfile`, `Gemfile.lock`, `Rakefile`
  (`GEM_DIRS`), `.github/workflows/ci.yml` (as duas listas `for gem in` e o
  comentário da linha 49), `benchmarks/` (`Gemfile`, `Gemfile.lock`,
  `README.md`, `support/database.rb`, `repository_allocations.rb`,
  `apps/boto/db_repository.ru`), os `Gemfile.lock` e `AGENTS.md` dos cinco
  exemplos, o `AGENTS.md` do tutorial, o template
  `gems/boto-rb-cli/templates/solution/AGENTS.md.erb`, o aviso
  `gems/boto-rb-cli/lib/boto/cli/warnings/sequel_usage.rb` (e o teste), o
  site (`guide/database.md`, `guide/repositories.md`,
  `guide/upgrading-to-3.md`, `reference/cli.md`, com os pares em
  `pt-BR/`), o `CHANGELOG.md`, o `CLAUDE.md`, a rule de performance e as
  skills `benchmark` e `commit` (scope `orm`).

## Tasks

### 1. Mover a camada e apagar a gem

- **Objetivo:** `git mv` de `gems/boto-rb-orm/lib/boto/orm/` e
  `lib/boto/orm.rb` para `gems/boto-rb-data/lib/boto/`, e de
  `gems/boto-rb-orm/test/boto/orm/` e `test/support/*` para
  `gems/boto-rb-data/test/`; um loader só (o do `database.rb`, com o
  `do_not_eager_load` dos adapters e sem o `require "boto/orm"`); `orm.rb`
  sem loader; `orm/version.rb` apagado; `bigdecimal` no gemspec da
  `boto-rb-data` no lugar da `boto-rb-orm`; o `test_helper.rb` da
  `boto-rb-data` ganha o `OrmTestHelper` e o `AllocationHelper`; o
  `loader_test.rb` vira o teste de que `lib/boto/orm` não cita o core nem o
  Repository; `gems/boto-rb-orm/` apagada (gemspec, `Rakefile`,
  `LICENSE`); a gem sai do `Gemfile`, do `GEM_DIRS` do `Rakefile`, das duas
  listas do `ci.yml` (o comentário da linha 49 passa a falar da
  `boto-rb-data`) e do `Gemfile.lock` (`bundle install`, com a plataforma
  `ruby` mantida); scope `orm` sai da skill `commit`. O único `require
  "boto/orm"` fora da gem, em `benchmarks/support/database.rb`, fica para a
  task 2.
- **Testes:** a suíte da `boto-rb-data` com os testes movidos (SQLite e
  PostgreSQL), os de alocação incluídos, com e sem YJIT; as suítes do CLI,
  do management-ui e da telemetria (que usam `Boto::Orm`) passam sem mudar
  asserção; o teste novo de camadas.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test` (com
  `BOTO_TEST_POSTGRES_URL` para o PostgreSQL) e, na raiz, `bundle exec rake
  test`.

### 2. Benchmarks

- **Objetivo:** os arquivos de `benchmarks/` que citam a `boto-rb-orm`
  passam a carregar só a `boto-rb-data`. O `benchmarks/Gemfile` mantém a
  linha condicional da `boto-rb-orm` (ela só entra quando a base medida, o
  `BOTO_ROOT`, ainda tem a pasta), com o comentário atualizado;
  `bundle install` em `benchmarks/` com a plataforma `ruby` mantida.
- **Testes:** os testes de `benchmarks/test/`; `ruby
  benchmarks/repository_allocations.rb` dá as mesmas alocações de antes
  (o código não muda, só o lugar).
- **Depende de:** 1.
- **Comando:** `cd benchmarks && bundle exec ruby -Itest -e
  'Dir["test/**/*_test.rb"].each { require_relative _1 }'`.

### 3. Exemplos, AGENTS.md e o aviso do Sequel

- **Objetivo:** os `Gemfile.lock` dos cinco exemplos sem a `boto-rb-orm`
  (com `examples/script/install_gems` e `bundle lock` em cada um, como a
  rule `examples.md` descreve; plataforma `ruby` mantida); o
  `AGENTS.md.erb` e as cópias (exemplos e tutorial, renderizadas de novo
  pelo `boto new` como na task 15 do plano de storage) falam da camada de
  banco da `boto-rb-data`; a mensagem do `sequel_usage.rb` diz "replaces
  Sequel with its own database layer in boto-rb-data", com o teste.
- **Testes:** os do CLI que conferem o template e o aviso; `bin/boto test`
  num exemplo com banco (o `store`).
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 4. Site, CHANGELOG e contexto do Claude

- **Objetivo:** as páginas do site que citam a `boto-rb-orm` (en e pt-BR)
  apontam para a `boto-rb-data` (o link vai para
  `gems/boto-rb-data/lib/boto/orm`); o `CHANGELOG.md` troca a linha da gem
  nova por uma linha da `boto-rb-data` com o mesmo conteúdo e o mesmo
  benchmark, e as outras menções; o `CLAUDE.md` tira a `boto-rb-orm` da
  árvore e do roadmap (a camada fica descrita no item "Banco"); a rule de
  performance troca o path `gems/boto-rb-orm/lib/**/*.rb` (já coberto pelo
  da `boto-rb-data`); a skill `benchmark` deixa de citar a gem.
- **Testes:** a prova do `.claude/rules/docs-site.md`.
- **Depende de:** 1.
- **Comando:** a prova, de `site/`, com `timeout 300`.

## Paralelismo

A 1 primeiro. Depois, 2, 3 e 4 em paralelo (arquivos diferentes; só a 4
mexe no `CHANGELOG.md` e no site, só a 3 no `AGENTS.md`).

## Fechamento

- Suíte completa com e sem YJIT, com o PostgreSQL.
- `benchmarks/repository_allocations.rb` com o mesmo número da linha de base
  de `benchmarks/results/2026-12-11-orm.md`.
- Proposta 0071 com a emenda marcada como implementada; este plano
  concluído; `sync-claude-context`.
- Antes da tag `v3.0.0`, o trusted publisher só para a `boto-rb-storage` e a
  `boto-rb-storage-s3` (a `boto-rb-orm` não sai mais).
