# Plano: consultas completas, escrita em lote e desempenho sob carga

Proposta: [0075](../proposals/0075-query-and-batch-writes.md) (aprovada).

Status: concluído (2026-12-17). Medição: [2026-12-17-orm-0075](../../benchmarks/results/2026-12-17-orm-0075.md).

## Objetivo

Entregar na `boto-rb-data`, para a 3.0:
- o bloco 0: pool justo, `Boto::Model.restore` com conferência por dialeto e `update` num round trip;
- o builder completo: `values`, `distinct`, agregados, `last`, `includes`, `group`/`having` e os cinco joins;
- a escrita em lote (`insert_many`, `update_many`, `delete_many`) e o upsert;
- os ganchos `after_commit`/`after_rollback`.

Cada um entra com teste de alocação, testes em SQLite e PostgreSQL, benchmark, site e CHANGELOG.

## Fora de escopo

- `LATERAL`, `NATURAL JOIN`, `USING` e a simulação de `RIGHT`/`FULL` no SQLite antigo (proposta, "Alternativas descartadas").
- Entidades parciais (`select` no Repository) e `insert_many`/`upsert_many` devolvendo entidades.
- Callbacks no model e `publish` que se adia sozinho.

## Fatos do código que o plano segue

- **Pool** (`orm/pool/connections.rb`):
  - os livres ficam num `Thread::Queue` (`@idle`), e o `acquire` faz `@idle.pop(timeout: 0)` antes de esperar: é a injustiça;
  - o `@mutex` só guarda o `@opened`;
  - o `stats[:waiting]` vem de `@idle.num_waiting`.
- **Transação** (`orm/transaction.rb`):
  - `Transaction.run` usa `pool.current_hold`;
  - a de fora abre com `outer`, a de dentro sem `savepoint` só faz `yield`;
  - `scope` fecha com `leave`, e `@hold.depth` conta os níveis;
  - o `test_transaction` (`repository/writing.rb:59`) é um `database.transaction(rollback: :always)` com a fiber marcada por `Boto::Concurrency::TEST_TRANSACTION`.
- **Query** (`orm/query.rb`, 114 linhas):
  - é imutável;
  - os passos fazem `with_clauses`, sobre o `Clauses` (`query/clauses.rb`, um `Data`);
  - os finais estão em `query/executing.rb`;
  - o SQL sai do `query/compiler.rb` (147 linhas);
  - `resolve(name)` confere os nomes: no Repository pelo `@column`, no pool só Symbol.
- **Executores:** `Query::Executor` (pool) e `Repository::QueryExecutor`. O segundo recusa `select` parcial (`refuse_partial_select!`) e carimba o `updated_at` (`stamped`).
- **Leitura no Repository:**
  - `Reading#select_rows` lê as linhas;
  - o `RowReader` monta as entidades: `entities`/`entity`/`build`, com `decoders`;
  - o `ModelMapper#build(row, relations)` monta pelo `new`, e o `convert(index, value)` aplica os conversores (JSON, `Attachment`, `LocalTime`);
  - o `ModelMapper#schema_errors(table, schema)` compara campo e coluna no boot;
  - o `Including` carrega as relações (`belongs_to`, `has_many`).
- **`update` com model** (`repository/model_writing.rb#update_model`): `find`, `with`, `row_for` com todas as colunas e `statements.update(row.keys)`, ou seja, 2 statements e todas as colunas.
- **`Boto::Orm::Schema`:**
  - lê as colunas (`columns_by_table`, com `db_type` e `nullable` em `Boto::Orm::Column`);
  - o `Schema::Postgres` já tem `indexes(table)`, usado pelas migrations; falta conferir o do SQLite;
  - o Repository não lê índices no boot.
- **Dialetos:** `orm/dialects/{common,postgres,sqlite}.rb` têm `returning?`. Não existem `max_binds` nem `enforces`.
- **Core:**
  - `Boto::Model::Compiler` (`gems/boto-rb/lib/boto/model/compiler.rb`) gera o `initialize(**attrs)` por string;
  - `input_names` é um Array congelado (`model.rb:141`);
  - `Check.unknown_keys` faz `include?` nele.
- **Testes:**
  - `cd gems/boto-rb-data && bundle exec rake test`;
  - um arquivo: `bundle exec ruby -Itest test/<caminho>`;
  - PostgreSQL com `BOTO_TEST_POSTGRES_URL` (sem a variável, os testes de PostgreSQL dão `skip`; a CI tem o banco);
  - SQL capturado por `test/support/sql_capture.rb`, alocação por `test/support/allocations.rb`.

## Tasks

### Bloco 0: desempenho do que já existe

#### 1. Pool justo

- **Objetivo:**
  - quem chega com alguém esperando entra no fim da fila, mesmo havendo conexão livre;
  - o `checkin` entrega direto ao mais antigo da fila (FIFO);
  - cada espera tem o próprio `Thread::Queue`, criado só sob disputa, e a fila de espera é um Array sob o `@mutex`;
  - no timeout, quem desiste sai da fila sob o mutex; se a entrega chegou no mesmo instante, ele usa a conexão;
  - conexão morta na devolução libera a vaga e acorda o primeiro para abrir outra;
  - o `stats` mantém as chaves, com `waiting` contando a fila nova.
- **Arquivos:** alterar `gems/boto-rb-data/lib/boto/orm/pool/connections.rb`; criar `gems/boto-rb-data/lib/boto/orm/pool/waiters.rb` se o primeiro passar de ~100 linhas.
- **Testes:** criar `test/boto/orm/pool_fairness_test.rb`:
  - ordem de chegada com fibers (`Async`) e com threads;
  - quem chega não passa na frente;
  - timeout simultâneo à entrega não perde a conexão;
  - conexão morta acorda o próximo;
  - 100 fibers com pool 2 completam.

  No `pool_allocation_test.rb`, o caminho sem disputa sem alocação a mais. Os testes atuais de pool seguem passando.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

#### 2. `Boto::Model.restore` e `input_names` como Set (core)

- **Objetivo:**
  - o `Compiler` gera `self.restore(values, relations = nil)`, que recebe os valores na ordem dos campos, grava por posição, liga as relações como o `initialize` e congela, sem Hash, `**attrs` nem array de erros;
  - um model que redefine o próprio `initialize` levanta `Boto::Model::Invalid` de declaração no `compile!`;
  - `input_names` vira um `Set` congelado.
- **Arquivos:** alterar `gems/boto-rb/lib/boto/model/compiler.rb`, `gems/boto-rb/lib/boto/model.rb` e, se usar o Array, `gems/boto-rb/lib/boto/model/check.rb`.
- **Testes:** `gems/boto-rb/test/boto/model/restore_test.rb`:
  - grava por posição e congela;
  - relações;
  - `new` segue validando tudo;
  - `initialize` redefinido levanta;
  - `input_names` é `Set` e `frozen?`.

  Mais um teste de alocação: o `restore` de 9 campos aloca só a instância.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

#### 3. Leitura pelo `restore`, com conferência por dialeto

- **Objetivo:**
  - `dialect.enforces` diz o que o banco garante: PostgreSQL `%i[not_null type varchar_length numeric_precision]`, SQLite `%i[not_null]`;
  - no `prepare!`, `Mapping::ReadChecks` calcula, por campo, se a leitura ainda confere, pela regra da proposta: obrigatório só pulado com `NOT NULL`; `max:` com `varchar(n)` e `n <= max`; `precision`/`scale` com `numeric(p, s)` iguais; qualquer outra restrição sempre conferida;
  - o `SELECT` sai na ordem dos campos do model, e o `ModelMapper#build` passa a chamar `restore` depois dos conversores;
  - os campos conferidos passam pelo `Check.value` e levantam o mesmo `Boto::Model::Invalid` com repository e id (o `RowReader#invalid_label`).
- **Arquivos:**
  - alterar `gems/boto-rb-data/lib/boto/orm/dialects/{common,postgres,sqlite}.rb`, `lib/boto/repository/mapping/model_mapper.rb`, `lib/boto/repository/row_reader.rb` e `lib/boto/repository/accessors.rb` (onde o `prepare!` monta o mapper);
  - criar `lib/boto/repository/mapping/read_checks.rb`.
- **Testes:** `test/boto/repository/mapping/read_checks_test.rb` e casos em `model_reading_test.rb`, nos dois bancos:
  - PostgreSQL com tabela que garante tudo não confere nada;
  - SQLite confere tipo, `max:` e `precision` mesmo com `varchar(n)` (texto gravado por SQL cru numa coluna `integer` levanta `Invalid` com o id);
  - `text` com `max:` confere;
  - coluna que aceita `NULL` em campo obrigatório confere;
  - relações do `includes`;
  - `LocalTime`, JSON e `Attachment` convertidos.

  No `allocation_test.rb`, `where` de 100 linhas com no máximo as linhas mais um model por linha.
- **Depende de:** 2.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

#### 4. `update` num round trip

- **Objetivo:**
  - o `update` com model valida só os campos pedidos (chave desconhecida, tipo, restrições, `nil` em obrigatório, relação como objeto vira a FK) antes de qualquer SQL;
  - grava só essas colunas e o `updated_at`;
  - no PostgreSQL faz `UPDATE ... RETURNING` com as colunas do model, montado pelo `restore` (1 statement); no SQLite, `UPDATE` e `find` (2);
  - id inexistente devolve `nil`; vale também para entidade `Data`.
- **Arquivos:** alterar `gems/boto-rb-data/lib/boto/repository/model_writing.rb`, `writing.rb`, `statements.rb` e `write_sql.rb`.
- **Testes:** `test/boto/repository/model_writing_test.rb`:
  - valida só o pedido (sem SQL capturado quando levanta);
  - só as colunas pedidas no SQL;
  - número de statements por banco;
  - id inexistente;
  - dois `update` concorrentes em campos diferentes preservam os dois.

  No `allocation_test.rb`, menos que os 43 objetos de hoje.
- **Depende de:** 2 e 3 (o `RETURNING` monta pelo mapper novo).
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

#### 5. Aviso do `boto check`: obrigatório em coluna que aceita `NULL`

- **Objetivo:** aviso (sem falhar) por campo obrigatório de model cuja coluna aceita `NULL`, com repository, campo e tabela.
- **Arquivos:** criar `gems/boto-rb-cli/lib/boto/cli/warnings/nullable_required_field.rb`, seguindo os vizinhos da pasta; ligar onde os avisos são registrados.
- **Testes:** o teste do aviso, ao lado dos outros testes de `warnings/`, com uma solution de fixture em SQLite.
- **Depende de:** 3 (usa o `ReadChecks` para saber o que a leitura confere).
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### Bloco 1: leitura

#### 6. `values` e `distinct`

- **Objetivo:**
  - `values(*names)`: com um nome devolve um Array plano, com mais de um um Array por linha, sem nomes `ArgumentError`;
  - ignora um `select` anterior;
  - no Repository decodifica com o decoder de cada membro (Hash membro -> decoder montado no `prepare!`), no pool devolve cru;
  - `distinct` vira `SELECT DISTINCT` em `all` e `values`; com a entidade inteira, `count` faz `COUNT(*)` sobre o `SELECT DISTINCT`.
- **Arquivos:** alterar `orm/query.rb`, `orm/query/clauses.rb`, `orm/query/compiler.rb`, `orm/query/executing.rb`, `orm/query/executor.rb` e `repository/query_executor.rb`.
- **Testes:**
  - `test/boto/orm/query/values_test.rb`: plano, pares, com `where`/`order`/`limit`, decodificado no Repository e cru no pool, coluna desconhecida e sem nomes levantam;
  - casos de `distinct` com `values` e `count`.

  No `compiler_allocation_test.rb` e no `allocation_test.rb`: `all` sem passos novos igual a antes, `values(:id)` menor que `all`.
- **Depende de:** 3.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

#### 7. Agregados e `count(nome)`

- **Objetivo:**
  - `sum`, `average`, `minimum` e `maximum` sob `where`/`distinct`, ignorando `order`/`limit`/`offset`;
  - sem linhas, `sum` devolve o zero do tipo e os outros `nil`;
  - tipos pelo decoder; `average` devolve `BigDecimal` em `decimal`/`integer` e `Float` em `float` (no SQLite, o decoder converte);
  - `sum`/`average` em coluna não numérica dá `ArgumentError` no Repository;
  - `count(nome)` conta os não nulos.
- **Arquivos:** criar `orm/query/aggregating.rb`; alterar `orm/query/executing.rb`, `orm/query/compiler.rb`, `orm/query/executor.rb` e `repository/query_executor.rb`.
- **Testes:** `test/boto/orm/query/aggregates_test.rb`: tipos (`BigDecimal`, `Time`, `Float`), tabela vazia, texto recusado, `limit` ignorado, `count(nome)` com `NULL`, nos dois bancos.
- **Depende de:** 6.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

#### 8. `last` e `includes` como passo

- **Objetivo:**
  - `last` inverte cada `order`; sem `order`, ordena por `id desc`;
  - sem `id` e sem `order`, ou com `limit`/`offset`, levanta `ArgumentError`;
  - aceita `includes:`;
  - `includes(*names)` vira passo do builder e soma com o da chamada final; no pool, `ArgumentError`.
- **Arquivos:** `orm/query.rb`, `orm/query/clauses.rb`, `orm/query/order.rb`, `orm/query/executing.rb`, `repository/query_executor.rb`.
- **Testes:** `test/boto/orm/query/last_test.rb` e `test/boto/repository/including_test.rb` (o passo).
- **Depende de:** 7.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

### Bloco 2: agrupamento e joins

#### 9. `group`, `having` e `Expression::Aggregate`

- **Objetivo:**
  - `group(*names)` faz os agregados (e o `count`) devolverem um Hash, com chave decodificada ou Array com dois ou mais nomes;
  - `values` com `group` devolve as combinações distintas;
  - `all`/`first`/`last`/`includes` com `group` levantam;
  - `query[:col].sum/.average/.minimum/.maximum/.count` dá um `Expression::Aggregate`, com os operadores do `Column`, para o `having` (sem `group`, levanta) e o `order(... .desc)`;
  - valores por bind.
- **Arquivos:**
  - criar `orm/query/expression/aggregate.rb` (e `compiler/grouping.rb` se o compiler passar de ~250 linhas);
  - alterar `orm/query/column.rb`, `orm/query.rb`, `orm/query/clauses.rb`, `orm/query/compiler.rb` e `orm/query/aggregating.rb`.
- **Testes:** `test/boto/orm/query/group_test.rb`: um e dois nomes, `count` agrupado, `having` com cada agregado, `order` por agregado, as recusas, nos dois bancos.
- **Depende de:** 8.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

#### 10. Joins no pool (forma geral)

- **Objetivo:**
  - `joins`, `left_joins`, `right_joins`, `full_joins` e `cross_joins` com alvo Symbol, `as:` e `on:`;
  - `on:` obrigatório, menos no `cross_joins`, que o recusa;
  - apelido padrão é o nome da tabela; repetido levanta; `as:` é obrigatório no auto-join;
  - `query[:apelido, :col]` e `[:apelido, :col]` em `values`/`group`/agregados (um `query[...]` ali levanta);
  - coluna de apelido ainda não ligado levanta;
  - com join, todas as colunas saem qualificadas;
  - os joins entram na ordem dos passos;
  - `Boto::Orm::Unsupported`: o `:database` guarda a versão do SQLite no boot, e `right_joins`/`full_joins` abaixo da 3.39 levantam antes do SQL.
- **Arquivos:**
  - criar `orm/query/join.rb` (`Data.define(:kind, :table, :alias, :condition)`), `orm/query/joining.rb`, `orm/unsupported.rb` e `orm/query/compiler/joins.rb` se o compiler passar de ~250 linhas;
  - alterar `orm/query.rb`, `orm/query/clauses.rb`, `orm/query/compiler.rb`, `orm/dialects/sqlite.rb` e `orm/adapters/sqlite.rb` (a versão).
- **Testes:** `test/boto/orm/query/joins_test.rb`: os cinco tipos, auto-join, `on:` com apelido anterior, nomes iguais nas duas tabelas, `left_joins` com `null` para órfãos, as recusas, versão injetada abaixo da 3.39, nos dois bancos.
- **Depende de:** 9.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

#### 11. Joins no Repository

- **Objetivo:**
  - `joins(:relação, ...)` monta o `ON` pela chave do `belongs_to`/`has_many`, com apelido igual ao nome;
  - na forma geral, o alvo é um Repository e `query[:apelido, :membro]` é conferido contra a entidade dele;
  - relação desconhecida dá `UnknownAssociation`;
  - `all`/`first`/`last` leem só as colunas da principal;
  - com `right_joins`/`full_joins`, só `values`, `count`, agregados e `exists?`;
  - as relações e as chaves de join são montadas no `prepare!`.
- **Arquivos:** alterar `orm/query/joining.rb`, `repository/query_executor.rb`, `repository/reading.rb` (`query`), `repository/mapping/model_mapper.rb` (`association`) e `repository/accessors.rb`.
- **Testes:** `test/boto/repository/joins_test.rb`: `belongs_to` e `has_many`, forma geral com outro Repository, coluna ligada em `where`/`values`/`group`, as recusas.
- **Depende de:** 10.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

### Bloco 3: escrita em lote e upsert

#### 12. `max_binds`, lotes, `insert_many` e `delete_many`

- **Objetivo:**
  - `dialect.max_binds` (SQLite 32766, PostgreSQL 65535);
  - `Repository::Batches` corta as linhas pelo limite e abre uma `transaction` quando há mais de um statement;
  - `insert_many(rows)`: mesmas chaves em todas (senão `ArgumentError` com o índice), `entity.new` por linha com model, timestamps de uma leitura do relógio, um `INSERT ... VALUES` por lote, devolve a contagem;
  - `delete_many(ids)` faz `WHERE id IN` por lote, com ids repetidos contados uma vez;
  - lista vazia devolve `0` sem SQL;
  - violação vira `Violations`.
- **Arquivos:**
  - criar `repository/batches.rb` e `repository/bulk_writing.rb`;
  - alterar `repository/write_sql.rb` (`insert_rows`), `orm/dialects/{common,postgres,sqlite}.rb` e `repository.rb` (incluir o módulo).
- **Testes:** `test/boto/repository/bulk_writing_test.rb`: formas, timestamps iguais, vários lotes com `max_binds` baixo injetado, violação desfaz tudo, model inválido não grava nada, statements = lotes.

  No `allocation_test.rb`, alocação por linha constante e abaixo de um `create`.
- **Depende de:** 4 (o `writing.rb`); roda em paralelo com 6 a 11.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

#### 13. `update_many`

- **Objetivo:**
  - cada Hash traz `id` e os campos, validados só no pedido, como o `update` da task 4, e sem `SELECT`;
  - as linhas são agrupadas por forma;
  - no PostgreSQL, um `UPDATE t SET ... FROM (VALUES ($1::tipo, ...)) AS v(...) WHERE t.id = v.id` por lote e forma, com o cast do `db_type` de `Boto::Orm::Column`;
  - no SQLite, um `UPDATE` por linha com o statement da forma em cache;
  - id inexistente não conta.
- **Arquivos:** alterar `repository/bulk_writing.rb` e `repository/write_sql.rb`.
- **Testes:** em `bulk_writing_test.rb`: formas variadas, statements por banco (1 por lote e forma no PostgreSQL), casts com `integer`, `bigint`, `numeric`, `timestamp`, `json` e `NULL`, sem `SELECT` capturado.
- **Depende de:** 12.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

#### 14. `upsert` e `upsert_many`

- **Objetivo:**
  - `INSERT ... ON CONFLICT (<unique_by>) DO UPDATE SET col = excluded.col`;
  - `unique_by:` é conferido contra os índices únicos (ou a PK) lidos no primeiro upsert de cada repository (`UnknownUniqueIndex`), com o `indexes(table)` do `Schema::Postgres` e o equivalente do SQLite (`PRAGMA index_list`/`index_info`) se ainda faltar;
  - `update:` limita as colunas; `update: []` levanta;
  - `created_at` só entra na inserção, `updated_at` nas duas;
  - `upsert` devolve a entidade: `RETURNING` no PostgreSQL, releitura pelo `unique_by` no SQLite;
  - `upsert_many` devolve a contagem.
- **Arquivos:**
  - criar `repository/upserting.rb` e `repository/errors/unknown_unique_index.rb`;
  - alterar `repository/write_sql.rb`, `orm/schema/sqlite.rb` (se faltar `indexes`) e `repository/accessors.rb`.
- **Testes:** `test/boto/repository/upsert_test.rb`: insere e atualiza, `unique_by` composto, `update:` limitado e vazio, `created_at` preservado, índice inexistente, entidade devolvida, statements por banco.
- **Depende de:** 13.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

### Bloco 4: ganchos de transação

#### 15. `after_commit` e `after_rollback`

- **Objetivo:**
  - fila de ganchos por nível na `Transaction`, criada no primeiro registro;
  - `after_commit` roda depois do `COMMIT` da de fora, na ordem, fora da transação; sem transação, roda na hora;
  - `after_rollback` roda depois do `ROLLBACK`; sem transação, é ignorado;
  - savepoint desfeito roda os `after_rollback` dele e descarta os `after_commit` dele;
  - erro num `after_commit`: os outros rodam e o primeiro erro sobe; erro num `after_rollback`: os outros rodam, ele vai ao log e sobe o erro original;
  - dentro do `test_transaction`, o nível marcado por `TEST_TRANSACTION` não conta como "de fora": o `after_commit` roda quando a transação logo abaixo dele termina;
  - expostos no `Boto::Orm::Pool` e no Repository (classe e instância).
- **Arquivos:**
  - criar `orm/transaction/hooks.rb`;
  - alterar `orm/transaction.rb`, `orm/pool.rb` (e `orm/pool/hold.rb`, se a fila ficar no hold), `repository/writing.rb` e `repository/instance_delegation.rb`.
- **Testes:** `test/boto/orm/transaction_hooks_test.rb`: ordem, `publish` dentro funciona, rollback, savepoint desfeito, sem transação, erros, dentro de `test_transaction`, transação sem gancho sem alocação a mais.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

### Fechamento

#### 16. Suíte `benchmarks/orm`

- **Objetivo:**
  - as operações novas no catálogo (`Operations`), cada uma com o equivalente do Sequel e do ActiveRecord e conferida antes de medir:
    - `values` contra `select_map`/`pluck`;
    - `sum`;
    - `insert_many` contra `multi_insert`/`insert_all`;
    - `upsert_many` contra `insert_conflict.multi_insert`/`upsert_all`;
    - `update_many` contra um `update` por linha numa transação;
  - rodar e gravar o relatório em `benchmarks/orm/reports/`, conferindo as metas do bloco 0 e as da seção Performance da proposta.
- **Arquivos:** `benchmarks/orm/lib/orm_bench/` (operações e adapters) e o relatório.
- **Testes:** `benchmarks/orm/test/`.
- **Depende de:** 1 a 14.
- **Comando:** `cd benchmarks/orm && bundle exec rake test`; a medição conforme o `benchmarks/orm/README.md`.

#### 17. Site e CHANGELOG

- **Objetivo:**
  - no guia de dados, nas duas línguas: consultas (`values`, agregados, `group`, joins), lote, upsert e ganchos de transação;
  - referências do `Boto::Orm::Query` e do `Boto::Repository`;
  - no "Upgrading to 3.0": a tabela do Sequel/ActiveRecord para o Boto e o BREAKING do `initialize` redefinido;
  - CHANGELOG em `Unreleased`, com um item por bloco e as mudanças de comportamento da seção "Compatibilidade".
- **Arquivos:** `site/` (seguir `.claude/rules/docs-site.md`) e `CHANGELOG.md`.
- **Testes:** `cd site && bundle exec jekyll build`.
- **Depende de:** 1 a 15.
- **Comando:** `cd site && bundle exec jekyll build`.

## Ordem

- Rodada 1, em paralelo: 1, 2 e 15 (pool, core e transação, sem arquivos em comum).
- Rodada 2: 3.
- Rodada 3, em paralelo: 4 e 5.
- Rodada 4, em paralelo: a cadeia 6 → 7 → 8 → 9 → 10 → 11 (builder e compilador, um de cada vez) e a cadeia 12 → 13 → 14 (escrita).
  - O único arquivo em comum é o `orm/dialects/*`: a 10 mexe só no `sqlite.rb`, a 12 acrescenta o `max_binds` aos três.
  - Se o conflito aparecer, a 12 roda depois da 10.
- Rodada 5: 16 e 17.

## Fechamento

- Suíte completa das gems tocadas (`boto-rb`, `boto-rb-data`, `boto-rb-cli`), com YJIT ligado e desligado e com `BOTO_TEST_POSTGRES_URL`, mais `bundle exec rake rubocop`.
- Skill `benchmark`: `benchmarks/repository_allocations.rb` antes e depois (o `find`, o `where` e o `update`) e o `db_repository`.
- `sync-claude-context`.
