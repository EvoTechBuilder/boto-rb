# Plano: prepared statements no PostgreSQL

Proposta: [0076](../proposals/0076-postgres-prepared-statements.md) (aprovada).

Status: concluído (2026-12-17). Medição: [2026-12-17-orm-0076](../../benchmarks/results/2026-12-17-orm-0076.md).

## Objetivo

O adapter PostgreSQL da `Boto::Orm` passa a preparar o SQL que roda pela
segunda vez na mesma conexão. O cache por conexão tem LRU de 256, trata o
schema que mudou (`0A000`) e pode ser desligado com `prepared_statements:
false` no `Boto::Orm.connect` e no `config/database.yml`.

## Fora de escopo

- Preparar no SQLite: o `Adapters::Sqlite::StatementCache` já faz isso.
- `plan_cache_mode` ou qualquer `SET` na sessão: fica no guia, como saída
  para o plano genérico.
- Limiar ou tamanho do LRU configuráveis: viram constantes.

## Fatos do código que o plano segue

- **Toda consulta passa por um lugar só:**
  `Adapters::Postgres#with_result(sql, binds)` em
  `orm/adapters/postgres.rb` chama `@connection.exec_params(sql,
  encode_binds(binds))`, dentro de `translating_errors`, e limpa o resultado
  no `ensure`. É por ali que passam `select`, `select_column`,
  `select_with_columns`, `execute` e `insert`.
- **Os erros do driver:** `translating_errors` traduz o `PG::Error` por
  `ErrorTranslation.error_class(e)`, e `e.result&.error_field(PG::PG_DIAG_SQLSTATE)`
  dá o SQLSTATE.
- **O estado da transação:** vem de `@connection.transaction_status`, que é
  `PG::PQTRANS_IDLE` fora de transação.
- **De onde vêm as opções:**
  - o adapter é criado em `orm/pool/connections.rb:99`, com
    `@target.adapter_class.connect(time_zone: @time_zone, **@target.settings)`;
  - o `Pool.new` (`orm/pool.rb:19`) e o `Boto::Orm.connect` (`orm.rb:12`)
    repassam `time_zone:` do mesmo jeito; o `prepared_statements:` segue
    esse caminho;
  - o `Adapters::Sqlite.connect` precisa aceitar a opção e ignorá-la.
- **No `database.yml`, o `pool_timeout` é o modelo:**
  - fica em `ConnectionSettings::FIELDS`;
  - o tipo é conferido em `connection_settings/values.rb` (`NUMBER_KEYS`);
  - o `OrmUrl` o deixa fora da URL;
  - o `Database::Connections.open` o lê das `options`
    (`checkout_timeout(options)`).

## Tasks

### 1. `StatementCache` do PostgreSQL

- **Objetivo:** criar `Boto::Orm::Adapters::Postgres::StatementCache`, Ruby
  puro. A interface:
  - `name_for(sql)` devolve `nil` na primeira vez que vê o SQL e, da
    segunda em diante, o nome do statement preparado (`boto_<n>`, com
    contador próprio);
  - para preparar, chama `@connection.prepare(name, sql)`;
  - acima de `STATEMENT_LIMIT = 256`, tira o mais antigo com
    `@connection.exec("DEALLOCATE #{name}")`;
  - a contagem dos SQLs vistos uma vez tem o mesmo limite;
  - o acerto reinsere a chave no Hash (delete e store), sem alocar;
  - `forget(sql)` tira o statement do cache e roda o `DEALLOCATE`, sem
    levantar se ele não existe no servidor.
- **Arquivos:**
  - `gems/boto-rb-data/lib/boto/orm/adapters/postgres/statement_cache.rb`
  - `gems/boto-rb-data/test/boto/orm/adapters/postgres/statement_cache_test.rb`
- **Testes**, com um dublê de conexão que grava as chamadas:
  - na primeira chamada, devolve `nil` e não prepara;
  - na segunda, prepara e devolve o nome;
  - da terceira em diante, devolve o mesmo nome sem preparar de novo;
  - com 257 SQLs preparados, sai o mais antigo, com `DEALLOCATE` dele;
  - um SQL usado há pouco não sai;
  - os nomes não se repetem;
  - `forget` tira e manda `DEALLOCATE`;
  - um acerto não aloca: `allocations_during` em 100 acertos dá menos de 10
    objetos.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-data && bundle exec ruby -Itest test/boto/orm/adapters/postgres/statement_cache_test.rb`

### 2. O adapter usa o cache

- **Objetivo:**
  - `Adapters::Postgres.connect(time_zone: nil, prepared_statements: true,
    **settings)` cria o adapter com `StatementCache.new(connection)` ou com
    `nil`;
  - o `with_result` roda `exec_prepared(name, binds)` quando o cache dá um
    nome, e `exec_params` nos outros casos;
  - no `PG::FeatureNotSupported` com SQLSTATE `0A000` vindo de um prepared:
    - chama `forget(sql)`;
    - fora de transação (`transaction_status == PG::PQTRANS_IDLE`), roda
      de novo uma vez por `exec_params`;
    - dentro de transação, levanta o erro traduzido;
  - o `Adapters::Sqlite.connect` aceita `prepared_statements:` e ignora;
  - a classe `Postgres` passa de 116 linhas, então a escolha entre os dois
    `exec` e a nova tentativa ficam num método privado curto ou no próprio
    `StatementCache` (`run(sql, binds) { ... }`), sem passar de ~130
    linhas.
- **Arquivos:**
  - `gems/boto-rb-data/lib/boto/orm/adapters/postgres.rb`
  - `gems/boto-rb-data/lib/boto/orm/adapters/postgres/statement_cache.rb`
  - `gems/boto-rb-data/lib/boto/orm/adapters/sqlite.rb`
  - `gems/boto-rb-data/test/boto/orm/adapters/postgres_test.rb`
- **Testes**, com banco real (pulam sem `BOTO_TEST_POSTGRES_URL`):
  - depois de duas execuções do mesmo `SELECT`, `pg_prepared_statements`
    tem uma linha com esse SQL;
  - com `prepared_statements: false`, não tem nenhuma;
  - o `ALTER TABLE contract_items ADD COLUMN extra INTEGER` entre execuções
    de `SELECT * FROM contract_items WHERE id = $1`:
    - fora de transação, a execução seguinte volta com a coluna nova;
    - dentro de uma transação aberta com `BEGIN`, levanta um
      `Boto::Orm::Error`, e depois do `ROLLBACK` a próxima funciona;
  - o `select_column` do teste de alocação existente continua no teto,
    agora preparado;
  - o contrato inteiro (`AdapterContract`) passa com o cache ligado.
- **Depende de:** task 1.
- **Comando:** `cd gems/boto-rb-data && BOTO_TEST_POSTGRES_URL=... bundle exec ruby -Itest test/boto/orm/adapters/postgres_test.rb`

### 3. A opção no pool, no `Boto::Orm.connect` e no `database.yml`

- **Objetivo:**
  - `Boto::Orm.connect`, `Pool.new` e `Pool::Connections.new` aceitam
    `prepared_statements: true` e o repassam ao `adapter_class.connect`;
  - no `database.yml`:
    - a chave `prepared_statements` entra em `ConnectionSettings::FIELDS`;
    - o tipo é conferido em `connection_settings/values.rb`, que ganha
      `BOOLEAN_KEYS` com a mensagem no estilo das outras;
    - o `OrmUrl` a deixa fora da URL, como o `pool_timeout`;
  - `Database::Connections.open` lê `options.fetch(:prepared_statements,
    true)`.
- **Arquivos:**
  - `gems/boto-rb-data/lib/boto/orm.rb`
  - `gems/boto-rb-data/lib/boto/orm/pool.rb`
  - `gems/boto-rb-data/lib/boto/orm/pool/connections.rb`
  - `gems/boto-rb-data/lib/boto/database/connection_settings.rb`
  - `gems/boto-rb-data/lib/boto/database/connection_settings/values.rb`
  - `gems/boto-rb-data/lib/boto/database/orm_url.rb`
  - `gems/boto-rb-data/lib/boto/database/connections.rb`
  - testes em `test/boto/database/config_file_test.rb`,
    `test/boto/database/orm_url_test.rb` e `test/boto/orm/pool_test.rb`
- **Testes:**
  - `prepared_statements: false` no YAML chega às `options`;
  - `"no"` é recusado, com a mensagem que nomeia a chave;
  - a URL não ganha a chave;
  - um pool PostgreSQL com `prepared_statements: false` não prepara (pula
    sem banco);
  - `Boto::Orm.connect("sqlite::memory:", prepared_statements: false)`
    funciona.
- **Depende de:** task 2.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`

### 4. Benchmark

- **Objetivo:**
  - rodar a suíte `benchmarks/orm` (micro, PostgreSQL, boto, sequel e
    activerecord) antes, num commit anterior à task 2, e depois;
  - rodar o perfil de carga concorrente depois;
  - escrever `benchmarks/results/2026-12-17-orm-0076.md` com as tabelas e a
    meta da proposta:
    - p50 do `find` pelo menos 10% menor e abaixo do Sequel;
    - `where_1`, `update` e `create` sem piorar;
    - carga concorrente sem regressão.
- **Arquivos:** `benchmarks/results/2026-12-17-orm-0076.md`
- **Depende de:** task 3.
- **Feito por mim, não por subagente:** depende do Docker e de ler os
  relatórios.

### 5. Site, CHANGELOG e fechamento

- **Objetivo:**
  - `site/guide/database.md` e `site/pt-BR/guide/database.md` (seção
    "Configuration"): a chave `prepared_statements`, quando desligar
    (PgBouncer em modo transaction antes da 1.21) e o plano genérico
    (`plan_cache_mode`);
  - CHANGELOG em `Unreleased` / `Changed`;
  - o `CLAUDE.md` pela skill `sync-claude-context`;
  - o plano marcado como concluído.
- **Arquivos:**
  - `site/guide/database.md`
  - `site/pt-BR/guide/database.md`
  - `CHANGELOG.md`
  - `CLAUDE.md`
  - este plano
- **Testes:** build do site e `htmlproofer`, como diz
  `.claude/rules/docs-site.md`.
- **Depende de:** task 4.

## Ordem

As tasks 1, 2 e 3 rodam em sequência, cada uma num `task-runner` Haiku,
porque cada uma usa o que a anterior entrega. A 4 e a 5 ficam comigo. Cada
task vira um commit, com a suíte rodando com YJIT ligado e desligado e com
PostgreSQL.
