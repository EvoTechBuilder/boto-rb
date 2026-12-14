# Plano: `boto-rb-orm` no lugar do Sequel

Proposta: [0071](../proposals/0071-boto-rb-orm.md) (aprovada).
Status: **concluído** (2026-12-14). Resultado: `db_repository` de 21021 para 34495 req/s e de 83 para 20 alocações por request (`benchmarks/results/2026-12-11-orm.md`). Sai na 3.0.

## Objetivo

Criar a gem `boto-rb-orm` (pool, adapters SQLite e PostgreSQL, query builder,
DDL, schema) e trocar o Sequel por ela em toda a solução, com os métodos de
Repository sem `self.` e o `repository`/`repositories` nas operations,
endpoints e middlewares. Com o mínimo de alocação possível por query.

## Fora de escopo

Joins, scopes e associações novas; MySQL; prepared statements no servidor do
Postgres; réplicas. O `boto check` da transição sai na 2.7 (task 1), antes do
resto, que vira a 3.0.

## Regras de alocação (valem para toda task)

O caminho de cada query é caminho quente. Toda task segue
`.claude/rules/performance.md` e mais:

- **Boot compila, a query só executa.** SQL dos `Statement`s, identificadores
  com aspas, mapa coluna -> posição, decoder por coluna e lista de colunas
  saem prontos e congelados no boot. Nada de `String#+`, interpolação ou
  `format` por query no caminho dos métodos básicos do Repository.
- **Sem hash intermediário de linha.** O adapter entrega a linha como Array
  (na ordem das colunas pedidas), e o mapper monta o model por índice
  calculado no boot. A linha não vira `{coluna: valor}` no meio.
- **Um Array de binds por chamada**, e só ele; nada de `map`/`to_h`/`merge`
  em cima dos filtros no `find`/`create`/`update`/`delete`.
- **`where(**filtros)`** guarda o SQL compilado por conjunto de chaves
  (cache congelado por Repository, limitado a `WHERE_CACHE_SIZE = 64`
  formas; acima disso compila sem guardar).
- **Query builder** pode alocar (um objeto por passo, é imutável), mas o
  `Compiler` escreve num único buffer de String por compilação.
- **Pool:** checkout e checkin sem alocar (`Fiber[]` + fila pré-criada);
  dentro de `transaction`, zero alocações de pool.
- **Instrumentação:** sem assinante, uma checagem e nada mais
  (`Process.clock_gettime` só com assinante).
- **Prova:** cada task com caminho quente tem teste de alocação no padrão de
  `gems/boto-rb-telemetry/test/boto/telemetry/metrics/collector_test.rb`
  (`GC.stat(:total_allocated_objects)` em volta de N chamadas depois de
  aquecer), com o teto escrito como constante no teste.

## Tasks

Comando de teste padrão de uma gem: `cd gems/<gem> && bundle exec rake test`
(e de novo com `RUBY_YJIT_ENABLE=1`). Postgres local opcional:
`BOTO_TEST_POSTGRES_URL=postgres://localhost/boto_test`; sem a variável, os
testes de Postgres pulam (como o Redis).

### 1. Transição na 2.7: avisos do `boto check`

- **Objetivo:** `boto check` avisa sobre `Sequel` no código de um projeto
  (`src/` e `db/migrations/`) e sobre URL `mysql`/`mysql2`/`trilogy` no
  `database.yml`, apontando a proposta 0071. Um arquivo por aviso em
  `warnings/`, como os outros.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/check/warnings/sequel_usage.rb`,
  `.../warnings/mysql_database.rb`, registro onde os outros avisos são
  listados; testes espelhados em `gems/boto-rb-cli/test/`.
- **Testes:** projeto com `Sequel.ilike` num repository avisa com arquivo e
  linha; projeto sem não avisa; `database.yml` com `mysql2://` avisa.
- **Depende de:** nada. Sai num release 2.7 antes das outras tasks.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 2. Linha de base do benchmark

- **Objetivo:** guardar tempo e alocações por request dos cenários `db`,
  `db_repository` e `db_schema` com o Sequel, em
  `benchmarks/results/2026-12-11-sequel-baseline.md`, e as alocações de
  `find`, `where` (20 linhas) e `create` medidas direto no Repository
  (script em `benchmarks/repository_allocations.rb`, que fica para as
  próximas medições).
- **Testes:** o script roda e imprime as três medidas.
- **Depende de:** nada. Precisa terminar antes da task 11.
- **Comando:** `cd benchmarks && bundle exec ruby repository_allocations.rb`.

### 3. Esqueleto da gem `boto-rb-orm`

- **Objetivo:** gem com gemspec (sem dependência de runtime; `sqlite3` e `pg`
  só de desenvolvimento), `VERSION` igual às outras gems, Zeitwerk,
  `Rakefile`, `LICENSE`, `test_helper` com helpers `sqlite_url` (memória) e
  `postgres_url_or_skip`; `Boto::Orm::Errors` (`Error`, `ConnectionError`,
  `PoolTimeout`, `UniqueViolation`, `ForeignKeyViolation`,
  `NotNullViolation`); `gemspec path: "gems/boto-rb-orm"` no `Gemfile` da
  raiz e `pg` no grupo de teste; serviço `postgres:16` e
  `BOTO_TEST_POSTGRES_URL` no job de teste do `.github/workflows/ci.yml`;
  a gem na lista de release do CI.
- **Arquivos:** `gems/boto-rb-orm/{boto-rb-orm.gemspec,Rakefile,LICENSE}`,
  `lib/boto/orm.rb`, `lib/boto/orm/version.rb`, `lib/boto/orm/errors.rb`,
  `test/test_helper.rb`, `test/boto/orm/errors_test.rb`, `Gemfile`,
  `Gemfile.lock` (com a plataforma `ruby`), `.github/workflows/ci.yml`.
- **Testes:** hierarquia dos erros; `require "boto/orm"` carrega sem o core.
- **Depende de:** nada.

### 4. Dialetos

- **Objetivo:** `Boto::Orm::Dialects::Sqlite` e `Postgres`, puros (sem
  banco): `quote(identificador)` (dobra `"`; resultado congelado),
  `placeholder(n)` (`?` / `$n`, tabela congelada pré-montada até 256),
  `ilike` (SQLite: `LIKE` com `ESCAPE '\'`; Postgres: `ILIKE`),
  `escape_like(texto)`, `returning?`, `isolation_sql(nível)`,
  `savepoint_sql(nome)`.
- **Arquivos:** `lib/boto/orm/dialects/{sqlite,postgres}.rb` e testes.
- **Testes:** tabela de casos por dialeto; `quote` com `"` no nome;
  `placeholder` não aloca (teste de alocação).
- **Depende de:** 3.

### 5. Query builder e compiler

- **Objetivo:** `Boto::Orm::Query` imutável (`where` com hash ou expressão,
  `order`, `limit`, `offset`, `[]`, `sql(fragmento, *binds)`, `to_sql`) e
  `Query::Expression` (`== != < <= > >=`, `in`, `null`, `not_null`, `like`,
  `ilike`, `contains`, `starts_with`, `desc`, `asc`, `| & !`); valores
  Array -> `IN`, Range -> `BETWEEN`/`>=`, `nil` -> `IS NULL`.
  `Query::Compiler` escreve num buffer só e devolve `[sql, binds]` pelo
  dialeto. O `Query` recebe um `column:` (callable) que valida e traduz o
  nome da coluna (o Repository passa o `mapper.member`; sem ele, aceita
  qualquer Symbol). Os métodos finais (`all`, `first`, `count`, `exists?`,
  `delete`) chamam um `executor` injetado; aqui só a interface.
- **Arquivos:** `lib/boto/orm/query.rb`, `lib/boto/orm/query/{expression,compiler}.rb`
  e testes.
- **Testes:** `to_sql` por dialeto (tabela de casos), imutabilidade (builder
  parcial reaproveitado em dois ramos), `delete` sem `where` levanta,
  `contains` escapa `%`/`_`/`\`, coluna recusada pelo `column:` levanta,
  `sql` só aceita binds `?`.
- **Depende de:** 4.

### 6. Adapters e decoder

- **Objetivo:** `Adapters::Sqlite` (gem `sqlite3`; PRAGMA `foreign_keys=ON`,
  `journal_mode=WAL` em arquivo) e `Adapters::Postgres` (gem `pg`,
  `exec_params`, `type_map_for_results` básico): `connect(settings)`,
  `select(sql, binds) { |row_array| }`, `execute(sql, binds)` -> linhas
  afetadas, `insert(sql, binds)` -> id (`RETURNING` no Postgres,
  `last_insert_row_id` no SQLite), `close`, `alive?`. Erros do driver viram
  os de `Boto::Orm::Errors` sem a mensagem do driver. `Decoder` monta, a
  partir dos tipos das colunas, um decoder por posição (Time UTC, Date,
  BigDecimal, JSON, boolean, Integer) uma vez; o adapter aplica na linha
  Array, sem Hash.
- **Arquivos:** `lib/boto/orm/adapters/{sqlite,postgres}.rb`,
  `lib/boto/orm/decoder.rb`, `test/boto/orm/adapters/contract.rb` (módulo
  com a suíte comum) e `sqlite_test.rb`/`postgres_test.rb` que o incluem.
- **Testes:** ida e volta de cada tipo, erros de unique/FK/not null, id do
  insert, linhas afetadas; alocação de `select` de 20 linhas com teto.
- **Depende de:** 4.

### 7. Pool, transação e instrumentação

- **Objetivo:** `Boto::Orm::Pool` (`size:`, `checkout_timeout:` 5 s;
  conexão por fiber em `Fiber[]`, fila pré-criada, conexões abertas sob
  demanda até o `size`, `stats` -> `{size:, in_use:, waiting:}`,
  `disconnect`), `Transaction` (conexão presa à fiber durante o bloco,
  `isolation:`, `savepoint:`, `rollback: :always` interno; outra chave ->
  `ArgumentError`) e `Instrumentation` (`instrument { |sql, segundos| }`,
  devolve um handle para `unsubscribe`). `Boto::Orm.connect(url, size:,
  checkout_timeout:)` escolhe adapter e dialeto pela URL e recusa
  `mysql`/`mysql2`/`trilogy` com mensagem própria; URL mascarada no
  `inspect`.
- **Arquivos:** `lib/boto/orm/{pool,transaction,instrumentation}.rb`,
  `lib/boto/orm.rb` e testes.
- **Testes:** fibers concorrentes com `Async` (mais fibers que conexões),
  timeout levanta `PoolTimeout`, transação reusa a conexão, savepoint e
  rollback, isolation no Postgres, `stats`; checkout/checkin e
  `instrument` sem assinante sem alocar.
- **Depende de:** 6.

### 8. `Statement`, `pool.query`, `pool.execute`, `pool.schema`

- **Objetivo:** `Boto::Orm::Statement` (SQL congelado + aridade +
  decoders; `call(pool, binds)`), o executor do `Query` sobre o pool
  (finais devolvem Arrays de hashes só no `pool.query` sem Repository),
  `pool.execute(sql)`, e `Schema` (`tables`, `columns(tabela)` ->
  `Boto::Orm::Column(name:, type:, db_type:, null:, default:,
  primary_key:)`, `indexes(tabela)`) por `PRAGMA` no SQLite e
  `information_schema`/`pg_catalog` no Postgres.
- **Arquivos:** `lib/boto/orm/{statement,schema,column}.rb`,
  `lib/boto/orm/query/executor.rb` e testes.
- **Testes:** `Statement` executa sem alocar além do resultado (teto);
  schema dos dois bancos com os tipos que o `TypeCatalog` usa hoje
  (conferir `gems/boto-rb-data/lib/boto/database/type_catalog.rb`).
- **Depende de:** 5, 7.
- **Pendências das tasks 6 e 7:** o `TypeMaps` do adapter Postgres avisa
  "no type cast defined for type void" num `SELECT pg_sleep(...)`: mapear
  `void` para nil. Uma `transaction` aberta dentro do bloco de um
  `with_connection` pega uma segunda conexão (com `size: 1`, espera até o
  `PoolTimeout`): documentar no `with_connection`.

### 9. DDL

- **Objetivo:** `Boto::Orm::Ddl` gera o SQL de `create_table` (colunas,
  primary key, foreign key, índices), `alter_table` (`add_column`,
  `drop_column`, `rename_column`, `add_index`, `drop_index`,
  `add_foreign_key`), `drop_table`, por dialeto; no SQLite, `drop_column`
  e mudanças de FK pela recriação da tabela, como o Sequel faz. Entrada no
  formato que os recorders de `gems/boto-rb-data/lib/boto/migration/recorders/`
  já montam (ler antes).
- **Arquivos:** `lib/boto/orm/ddl.rb`, `lib/boto/orm/ddl/{sqlite,postgres}.rb`
  e testes.
- **Testes:** SQL por dialeto (tabela de casos) e cada operação aplicada num
  banco real conferida pelo `Schema`.
- **Depende de:** 8.

### 10. Conexão do `:database` e telemetria na `Boto::Orm`

- **Objetivo:** `Database::Connections` guarda `Boto::Orm::Pool`;
  `Plugins::Database` abre por `Boto::Orm.connect` (sem extensão de fiber,
  sem `logger:`, que passa a levantar com a mensagem da proposta);
  `ConnectionSettings`/`SqliteUrl` geram a URL e opções da `Boto::Orm`;
  `QueryHook` assina o `instrument`; health check pelo pool;
  `Boto::Telemetry::Metrics::DatabasePool` lê `pool.stats` (in_use deixa de
  ser `nil`). `boto-rb-data` passa a depender de `boto-rb-orm`.
- **Arquivos:** `gems/boto-rb-data/lib/boto/database/{connections,query_hook,connection_settings,sqlite_url}.rb`,
  `.../connection_settings/values.rb`, `lib/boto/plugins/database.rb`,
  `boto-rb-data.gemspec`,
  `gems/boto-rb-telemetry/lib/boto/telemetry/metrics/database_pool.rb`, testes
  das duas gems.
- **Testes:** os atuais das peças passam (asserções que citam Sequel são
  trocadas pela classe da Orm); MySQL recusado; `in_use` com número.
- **Depende de:** 8.

### 11. Repository sobre a `Boto::Orm` (leitura, escrita, `query`)

- **Objetivo:** `Reading`, `Writing` e `ModelWriting` usam `Statement`s
  montados no `bind!` (find por id, insert, update por id, delete por id,
  count) e o cache de `where` por chaves; `query` devolve
  `Boto::Orm::Query` da tabela com `column: mapper.member` e executor que
  monta entidades; com bloco, `ArgumentError` apontando o guia;
  `transaction(isolation:, savepoint:)`; `translate_violations` com os
  erros da Orm. `ModelMapper` monta o model a partir da linha Array por
  índices calculados no boot (sem Hash). `TypeCatalog.compatible?` e
  `check!` leem `Boto::Orm::Column`.
- **Arquivos:** `gems/boto-rb-data/lib/boto/repository.rb`,
  `lib/boto/repository/{reading,writing,model_writing,including}.rb`,
  `lib/boto/repository/mapping/*.rb`,
  `lib/boto/database/{type_catalog,entity_mapper}.rb` e testes.
- **Testes:** a suíte atual da `boto-rb-data` passa sem mudar asserções,
  menos as do `query`, reescritas para o builder; alocação de `find`,
  `where` (20 linhas) e `create` com teto **abaixo** da linha de base da
  task 2 (o teto é o número medido aqui, escrito no teste).
- **Depende de:** 2, 9, 10.

### 12. Métodos de Repository sem `self.`

- **Objetivo:** `Reading`/`Writing`/`ModelWriting` por `include`; uma
  instância por Repository, congelada, criada no `bind!` ou no primeiro uso;
  `method_added` define o repasse de classe (`public_send`) uma vez por
  método; `find_by_<campo>` no mesmo caminho; `def self.` segue valendo.
- **Arquivos:** `gems/boto-rb-data/lib/boto/repository.rb`,
  `lib/boto/repository/instance_delegation.rb` e
  `test/boto/repository/instance_methods_test.rb`.
- **Testes:** os da proposta (posicionais, nomeados, bloco, privado
  recusado, `def self.`, herança, instância congelada) e alocação: a
  chamada pela classe aloca o mesmo que a chamada direta à instância.
- **Depende de:** 11.

### 13. `repository` e `repositories`

- **Objetivo:** `Boto::Repository::Accessors` incluído em
  `Boto::Operation`, `Boto::Endpoint` e `Boto::Middleware` quando a
  `boto-rb-data` carrega; nome -> constante pelo inflector do Zeitwerk sob
  o namespace do projeto; forma explícita só no singular; resolução no
  `start` do `:database` (ou no primeiro uso, sem app); método privado que
  lê a constante guardada; `UnknownRepository` e `NameConflict`; nunca em
  `Boto::View`/`Boto::Component`.
- **Arquivos:** `gems/boto-rb-data/lib/boto/repository/accessors.rb`,
  `.../unknown_repository.rb`, `.../name_conflict.rb`,
  `lib/boto/database.rb` (inclusão), `lib/boto/plugins/database.rb`
  (resolução no boot) e testes.
- **Testes:** os da proposta; o método gerado não aloca.
- **Depende de:** 12.

### 14. Migrations na `Boto::Orm`

- **Objetivo:** `Database::Migrator` próprio sobre a tabela
  `schema_migrations(filename)` (compatível com a do Sequel), com
  `up`/`down`/`status` e trava contra execução simultânea;
  `Migration.define` sem `Sequel::Migration`; recorders escrevem no
  `Boto::Orm::Ddl`; `RawContext#execute` usa `pool.execute`; sai
  `Migration::TimestampMigrator`; `sequel` sai do gemspec.
- **Arquivos:** `gems/boto-rb-data/lib/boto/database/migrator.rb`,
  `lib/boto/migration.rb`, `lib/boto/migration/**`, gemspec, testes, e um
  fixture SQLite migrado pelo Sequel em
  `test/fixtures/sequel_migrated.sqlite3` (gerado antes da troca).
- **Testes:** suíte atual de migrations passa; banco do fixture não roda
  nada de novo; `grep -r Sequel gems/boto-rb-data/lib` vazio.
- **Atenção:** o core (`boto-rb`) e a `boto-rb-web` fazem `require
  "bigdecimal"` sem declarar a gem, e hoje a recebem por tabela (o Sequel
  depende dela). Ao tirar o `sequel`, conferir no `Gemfile.lock` quem ainda
  traz o `bigdecimal` e declará-lo nos gemspecs que o usam (a
  `boto-rb-orm` já declara).
- **Depende de:** 9, 11.

### 15. Management-ui na `Boto::Orm`

- **Objetivo:** `Monitor::SqlStore`, `InstanceWriter` e o schema das
  tabelas `boto_monitor_*` usam `pool.query`/`pool.execute`/`Ddl`.
- **Arquivos:** `gems/boto-rb-management-ui/lib/boto/management_ui/monitor/sql_store.rb`,
  `.../sql_store/*.rb`, gemspec, testes.
- **Testes:** suíte atual do management-ui em SQLite e Postgres.
- **Depende de:** 9.

### 16. CLI

- **Objetivo:** `boto db` e `MigrationBlueprint` sem `Sequel`;
  `RepositoryBlueprint` gera métodos sem `self.`.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/commands/db.rb`,
  `lib/boto/cli/generators/{migration_blueprint,repository_blueprint}.rb`,
  templates do gerador, testes.
- **Testes:** suíte atual do CLI; snapshot do repository gerado.
- **Depende de:** 14.

### 17. Exemplos

- **Objetivo:** os repositories dos cinco exemplos sem `self.`, o `search`
  do `taskboard` no builder, operations e endpoints com `repositories`
  onde chamam mais de um Repository; o aviso da task 1 some.
- **Arquivos:** `examples/*/apps/*/src/{repositories,operations,endpoints,middlewares}/**`
  (seguir `.claude/rules/examples.md`).
- **Testes:** smoke de cada exemplo (como na CI).
- **Depende de:** 13, 14, 16.

### 18. Benchmark e gate

- **Objetivo:** rodar a skill `benchmark` nos cenários da task 2 e o
  `repository_allocations.rb`; comparar com a linha de base; adicionar os
  cenários `db_repository` com Postgres. Nenhum cenário pode regredir em
  tempo nem em alocação.
- **Arquivos:** `benchmarks/results/2026-12-11-orm.md`,
  `benchmarks/support/database.rb` (sem Sequel), `benchmarks/apps/*/db*.ru`.
- **Depende de:** 11 a 14.

### 19. Site e CHANGELOG

- **Objetivo:** página do query builder e do `repository`/`repositories`,
  guia de migração 2.x -> 3.0, referência do Repository e do `:database`
  (en e pt-BR, `.claude/rules/docs-site.md`), tutorial se um passo usa
  `def self.` ou `query { }`; CHANGELOG `Unreleased` com "Breaking" e o
  número do benchmark.
- **Depende de:** 17, 18.

### 20. Fechar

Suíte completa com YJIT ligado e desligado, plano marcado como concluído,
skill `sync-claude-context` (CLAUDE.md: gem nova, Sequel fora, 3.0).

## Paralelismo

- Em paralelo no início: 1, 2, 3.
- Depois de 4: 5 e 6 em paralelo.
- Depois de 9: 10 e 15 em paralelo.
- O resto em sequência pelas dependências.
