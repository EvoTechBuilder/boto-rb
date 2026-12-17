# 0075: consultas completas, escrita em lote e desempenho sob carga na `boto-rb-data`

Status: aprovada (2026-12-17). Plano: [2026-12-17-query-and-batch-writes](../plans/2026-12-17-query-and-batch-writes.md).

## Problema

A camada `Boto::Orm` (proposta 0071) cobre o básico, mas o que o time da Evo
escreve no dia a dia ainda cai em SQL cru ou em N consultas:

- **Leitura parcial e agregados:** o builder só devolve entidades (`all`,
  `first`) ou números (`count`, `exists?`). Não há `values` (o `pluck`),
  `distinct`, `sum`/`average`/`minimum`/`maximum`, `last`, `group`/`having`
  nem joins (`INNER`, `LEFT`, `RIGHT`, `FULL`, `CROSS`). O `select` é recusado no Repository.
- **Escrita em lote:** gravar, atualizar ou apagar mil registros são mil
  `create`/`update`/`delete` (e mil `find`), sem tudo ou nada. Não há
  upsert.
- **Efeito depois da transação:** o `publish` é recusado dentro de
  `transaction` (o evento sairia antes do commit), mas não há onde agendar o
  efeito para depois do commit. O código acaba repetindo o `publish` fora do
  bloco, à mão.
- **Desempenho sob carga** (suíte `benchmarks/orm`, rodada de 2026-12-15, no
  PostgreSQL, contra Sequel com `sequel_pg` e ActiveRecord):
  - O pool não reparte as conexões: com mais fibers que conexões, quem
    devolve a conexão a pega de volta antes de quem espera. Com 50 workers e
    pool de 10, metade dos workers fez 1 operação em 5 s; com 25 workers por
    60 s, 165 `Boto::Orm::PoolTimeout`. O ActiveRecord, no mesmo cenário, não
    teve erro.
  - Ler muitas linhas custa 2,8x o do Sequel: as 100 linhas saem do pool em
    0,14 ms (504 objetos) e ficam prontas em 0,42 ms (1.111 objetos), porque
    cada linha passa por toda a validação do `Boto::Model`, com Hash,
    `**attrs`, array de erros e um `include?` num Array por campo.
  - `update` faz SELECT + UPDATE e regrava todas as colunas, não só as
    pedidas.

Já existem e **não mudam**: `first`, `count`, `exists?`, `order`, `limit`,
`offset` e `includes:` (em `all`/`first`), `query.where(...).update(...)` e
`delete_where`. Esta proposta só diz como eles se combinam com o que entra
(`group`, os joins, `includes` como passo do builder).

## API pública

### Leitura: o builder

```ruby
class Pedidos::OrderRepository < Boto::Repository
  def paid_ids      = query.where(status: "paid").order(:id).values(:id)          # => [1, 4, 9]
  def totals(cid)   = query.where(customer_id: cid).values(:id, :total)          # => [[1, 0.1999e2], ...]
  def statuses      = query.distinct.order(:status).values(:status)              # => ["new", "paid"]
  def revenue       = query.where(status: "paid").sum(:total)                    # => 0.1234e4
  def ticket        = query.average(:total)                                      # => 0.6170e2
  def oldest        = query.minimum(:created_at)                                 # => 2026-01-02 10:00:00 UTC
  def newest        = query.maximum(:created_at)
  def latest        = query.order(:created_at).last                              # entidade ou nil
  def with_items    = query.includes(:items).where(status: "paid").all

  def per_status    = query.group(:status).count                                 # => { "new" => 3, "paid" => 7 }
  def big_customers = query.group(:customer_id).having(query[:total].sum > 1000).sum(:total)
  # => { 7 => 0.1500e4, 9 => 0.2300e4 }

  def from_city(city)
    query.joins(:customer).where(query[:customer, :city] == city).all
  end
end
```

```ruby
pool = Boto::Database::Connections.for(:pedidos)
pool.query(:orders).where(status: "paid").values(:email)          # valores crus
```

#### `values(*names) -> Array`

- Um nome: Array plano. Dois ou mais: um Array por linha, na ordem dos
  nomes. Sem nomes: `ArgumentError`.
- Nomes pelo `resolve` do Query (no Repository, só membros da entidade, ou
  `[:associação, :campo]` com `joins`). Ignora um `select` anterior.
- No Repository, cada coluna sai com o decoder do `all` (igual ao campo da
  entidade); no pool, como o adapter devolve.
- Não monta entidade: é o caminho para ler muitas linhas. Na suíte
  `benchmarks/orm` (2026-12-15), 100 linhas custam 0,14 ms e 504 objetos até
  as linhas decodificadas e 0,42 ms e 1.111 objetos com os `Boto::Model`
  montados; o `values` fica na primeira faixa.

#### `distinct -> Query`

`SELECT DISTINCT`. Vale para `all`, `values` e `count` (`COUNT(DISTINCT
...)` quando há `values`/coluna; com a entidade inteira, `COUNT(*)` sobre o
`SELECT DISTINCT`).

#### `sum(name)`, `average(name)`, `minimum(name)`, `maximum(name)`

- Agregam a coluna sob `where`/`joins`/`distinct`; `order`, `limit` e
  `offset` não mudam o resultado (como no SQL, são ignorados).
- Sem linhas: `sum` devolve `0` (do tipo da coluna: `0` ou `BigDecimal("0")`),
  os outros `nil`.
- Tipos: `sum`, `minimum` e `maximum` saem com o decoder da coluna
  (`BigDecimal`, `Time`, `Date`...). `average` devolve `BigDecimal` para
  coluna `decimal` e `integer`, `Float` para `float` (no SQLite o `AVG`
  sempre volta `Float`; o decoder põe no tipo certo). Coluna não numérica no
  `sum`/`average`: `ArgumentError` no Repository (o tipo é conhecido no
  boot); no pool, o banco decide.

#### `last -> entidade | nil`

Inverte cada `order` (`asc` vira `desc`). Sem `order`, ordena por `id desc`;
Repository sem `id` e sem `order`: `ArgumentError` (não existe "último" sem
ordem). Com `limit` ou `offset`: `ArgumentError`, porque inverter a ordem
mudaria quais linhas entram no recorte. Aceita `includes:` como o `first`.

#### `includes(*names) -> Query`

O mesmo `includes:` do `all`/`first`, como passo do builder (soma com o da
chamada final). Uma consulta por relação, como hoje. Fora do Repository:
`ArgumentError` (o pool não conhece relações).

#### `group(*names)` e `having(expression) -> Query`

- Com `group`, os agregados devolvem um Hash: chave é o valor da coluna
  (decodificado), ou um Array com dois ou mais nomes; valor é o agregado.
  `count` também (`{ "paid" => 7 }`). `count(nome)` (com ou sem `group`)
  conta os valores não nulos da coluna, o que o `left_joins` precisa para
  dar `0` a quem não tem filho. `values` com `group` devolve as
  combinações distintas.
- `all`, `first`, `last` e `includes` com `group`: `ArgumentError` (uma
  linha agrupada não é uma entidade).
- `having` recebe uma condição feita de agregados da coluna:
  `query[:total].sum`, `.average`, `.minimum`, `.maximum` e `.count`
  (`Expression::Aggregate`, com os mesmos `==`, `<`, `>`, `in`... do
  `Column`). `having` sem `group`: `ArgumentError`.
- `order` aceita o agregado: `order(query[:total].sum.desc)`.

#### Joins: `joins`, `left_joins`, `right_joins`, `full_joins` e `cross_joins`

```ruby
class Pedidos::OrderRepository < Boto::Repository
  # Pela relação que o model declara (belongs_to/has_many): a chave vem dela.
  def from_city(city) = query.joins(:customer).where(query[:customer, :city] == city).all
  def without_items   = query.left_joins(:items).where(query[:items, :id].null).all
  def item_count      = query.left_joins(:items).group(:id).count([:items, :id])  # => { 1 => 3, 2 => 0 }

  # Forma geral: outro repository (ou tabela, no pool), com on: e as:.
  def with_coupon
    query.joins(Pedidos::CouponRepository, as: :coupon,
                on: query[:coupon_code] == query[:coupon, :code]).all
  end

  # Auto-join: as: é obrigatório quando a tabela já está na consulta.
  def replacements
    query.joins(Pedidos::OrderRepository, as: :original,
                on: query[:replaces_id] == query[:original, :id])
         .values(:id, [:original, :id])
  end

  def sizes_grid = query.cross_joins(Catalogo::SizeRepository, as: :size).values(:id, [:size, :name])
  def orphan_pairs = query.full_joins(:customer).where(query[:id].null | query[:customer, :id].null)
                          .values(:id, [:customer, :id])
end
```

```ruby
pool = Boto::Database::Connections.for(:pedidos)
orders = pool.query(:orders)
orders.left_joins(:customers, on: orders[:customer_id] == orders[:customers, :id])
      .values(:id, [:customers, :email])
orders.cross_joins(:sizes).count
```

| Método | SQL | `on:` |
|--------|-----|-------|
| `joins` | `INNER JOIN` | da relação ou obrigatório |
| `left_joins` | `LEFT OUTER JOIN` | da relação ou obrigatório |
| `right_joins` | `RIGHT OUTER JOIN` | da relação ou obrigatório |
| `full_joins` | `FULL OUTER JOIN` | da relação ou obrigatório |
| `cross_joins` | `CROSS JOIN` | recusado |

- **Duas formas.** Pela relação: `joins(:customer)` (um ou mais nomes), com
  o `ON` montado pela chave da relação (`belongs_to`/`has_many`), apelido
  igual ao nome da relação. Geral: `joins(alvo, as:, on:)`, com `alvo` um
  Repository (no Repository) ou um Symbol de tabela (no pool); o apelido
  padrão é o nome da tabela, e `as:` é obrigatório quando ela já está na
  consulta (auto-join ou a mesma tabela duas vezes). Relação desconhecida:
  `ArgumentError` (o mesmo do `includes`); apelido repetido:
  `ArgumentError`.
- **`on:`** é uma condição do builder (`==`, `<`, `&`, `|`, `null`...), com
  colunas dos dois lados; valores vão por bind. Coluna de apelido que ainda
  não entrou na consulta: `ArgumentError`. `cross_joins` com `on:`:
  `ArgumentError`.
- **Coluna ligada:** `query[:apelido, :membro]`, conferida contra a entidade
  do Repository ligado (no pool, só Symbol), é a forma das condições
  (`where`, `on:`, `having`). Em `values`, `group` e nos agregados (inclusive
  `count`), onde vai um nome, a coluna ligada vai como `[:apelido, :membro]`;
  passar ali um `query[...]` levanta `ArgumentError`.
- **Qualificação:** com qualquer join, todas as colunas saem qualificadas
  (`"orders"."id"`, `"original"."id"`), então nomes iguais não colidem.
- **O que o Repository devolve:** `all`, `first` e `last` leem só as
  colunas da entidade principal (a relação não é carregada: para isso,
  `includes`). Com `joins`, `left_joins` e `cross_joins` isso sempre dá
  uma entidade. Com `right_joins` e `full_joins` a linha principal pode
  faltar, então `all`/`first`/`last` levantam `ArgumentError` e só
  `values`, `count`, os agregados e `exists?` valem.
- **Linhas repetidas:** `has_many` e `cross_joins` repetem a linha
  principal; combine com `distinct` (documentado, sem `DISTINCT`
  automático).
- **Ordem:** os joins entram no SQL na ordem dos passos; um `on:` pode usar
  apelidos de joins anteriores.
- **Suporte no banco:** PostgreSQL tem os cinco. SQLite tem `RIGHT` e `FULL`
  desde a 3.39; abaixo dela, o boot do `:database` guarda a versão e o
  `right_joins`/`full_joins` levanta `Boto::Orm::Unsupported` com a versão
  encontrada, antes de qualquer SQL.

### Escrita em lote no Repository

```ruby
ItemRepository.insert_many([{ order_id: 1, sku: "A", quantity: 2 }, ...])   # => 3
ItemRepository.update_many([{ id: 1, quantity: 3 }, { id: 2, sku: "B-2" }])  # => 2
ItemRepository.delete_many([4, 7, 9])                                         # => 3

ProductRepository.upsert({ sku: "A-1", name: "Caneca", price: 29.9 }, unique_by: :sku)   # => entidade
ProductRepository.upsert_many(rows, unique_by: :sku)                                      # => 120
ProductRepository.upsert_many(rows, unique_by: %i[store_id sku], update: %i[price])
```

Regras comuns aos cinco:

- Mesmas validações do `create`/`update`/`delete`: chave desconhecida
  levanta, `id`/`created_at`/`updated_at` recusados como valor (no
  `update_many` o `id` só diz qual linha). Timestamps com uma leitura só do
  relógio. Com `Boto::Model`, antes de qualquer SQL, cada linha do
  `insert_many` e do upsert passa pelo `entity.new` (tipos, id gerado) e cada
  linha do `update_many` pela validação só dos campos pedidos do `update`.
- Lotes cortados pelo limite de binds do dialeto (`max_binds`: SQLite 32766,
  PostgreSQL 65535); mais de um lote (ou mais de um statement) roda numa
  `transaction`, ou na que já estiver aberta: tudo ou nada. Violação de
  constraint vira o erro do `create`/`update` (`Violations`).
- Lista vazia: `0` sem consulta.

#### `insert_many(rows) -> Integer`

Todas as linhas com as mesmas chaves (senão `ArgumentError` com o índice).
Um `INSERT ... VALUES (...), (...)` por lote. Devolve a quantidade gravada.

#### `update_many(rows) -> Integer`

Cada Hash com `id` e os campos daquela linha (formas podem variar). As
linhas são agrupadas por forma (o mesmo conjunto de campos) e cada grupo vira
um statement por lote, numa transação. Como no `update` (bloco 0), com model
cada linha valida só os campos pedidos, sem ler os registros atuais: o
resto já está no banco e é válido. Id inexistente não conta.

- **PostgreSQL:** `UPDATE t SET a = v.a, ... FROM (VALUES ($1::bigint,
  $2::integer), ...) AS v(id, a, ...) WHERE t.id = v.id`. O cast de cada
  coluna vem do `db_type` que o boot já lê do schema (`Boto::Orm::Column`), o
  que resolve o tipo perdido dos binds sem cast. É 1 round trip por lote e
  forma, não N.
- **SQLite:** um `UPDATE` por linha com o statement do cache da forma. O
  banco roda no processo, então o round trip não pesa como no PostgreSQL.

Por que importa: na suíte `benchmarks/orm`, um statement simples no
PostgreSQL local custa de 0,5 a 0,6 ms (`delete` e `create`), quase todo de
round trip. Mil `UPDATE`s por linha passariam de meio segundo só de ida e
volta.

#### `delete_many(ids) -> Integer`

`DELETE ... WHERE id IN (...)` por lote. Ids repetidos contam uma vez.

#### `upsert(attrs, unique_by:, update: nil) -> entidade` e `upsert_many(rows, unique_by:, update: nil) -> Integer`

- `INSERT ... ON CONFLICT (<unique_by>) DO UPDATE SET col = excluded.col`
  (mesma sintaxe no SQLite 3.24+ e no PostgreSQL).
- `unique_by:` obrigatório: um membro ou um Array, que precisa ter um índice
  único (ou ser a chave primária) na tabela; conferido contra os índices
  lidos no boot (`UnknownUniqueIndex`), não pelo erro do banco.
- `update:` limita as colunas atualizadas no conflito; padrão: todas as
  enviadas menos as de `unique_by`. `created_at` só entra na inserção;
  `updated_at` entra nas duas. `update: []` levanta `ArgumentError`: sem
  coluna a atualizar o SQL seria `DO NOTHING`, e o `upsert` não teria linha
  para devolver no conflito.
- `upsert` devolve a entidade gravada: com `dialect.returning?`
  (PostgreSQL) pelo `RETURNING` do próprio statement, num round trip; sem
  ele (SQLite), relida pelo `unique_by` numa segunda consulta. `upsert_many`
  devolve a quantidade de linhas afetadas.
- Com model, as linhas são validadas como no `create`.

### Desempenho do que já existe

Sem método novo: o que muda é como o pool, a leitura e o `update` trabalham.
Nenhuma assinatura pública muda.

#### Pool justo (`Boto::Orm::Pool::Connections`)

- Quem pede uma conexão com alguém já esperando entra no fim da fila, mesmo
  que haja uma livre naquele instante. Hoje o `@idle.pop(timeout: 0)` vem
  primeiro, e o fiber que acabou de devolver a conexão a pega de volta.
- A devolução entrega a conexão direto a quem espera há mais tempo (FIFO),
  sem passar pela fila de livres. Cada espera tem o próprio
  `Thread::Queue`, que funciona igual com fibers (o Fiber Scheduler) e com
  threads; a fila de quem espera é um Array protegido pelo `@mutex` que já
  existe.
- Timeout: quem desiste sai da fila sob o mutex. Se a entrega aconteceu no
  mesmo instante, ele usa a conexão que recebeu em vez de levantar. Conexão
  morta na devolução libera a vaga e acorda o primeiro da fila para abrir
  outra.
- Caminho sem disputa (conexão livre e ninguém esperando) sem alocação a
  mais; o `Thread::Queue` da espera só existe sob contenção.
- `stats` segue com as mesmas chaves; `waiting` passa a contar a fila nova.

#### Leitura sem revalidar o que o schema garante (`Boto::Model.restore`)

- `Boto::Model.restore(values, relations = nil)`, gerado pelo
  `Boto::Model::Compiler` como o `initialize`: recebe os valores na ordem
  dos campos, grava as variáveis por posição e congela. Sem Hash de
  atributos, sem `**attrs`, sem array de erros. É a porta dos repositories
  (a `boto-rb-data` e quem mais ler de um banco); quem monta um model a
  partir de dados de fora continua no `new`, que valida tudo.
- O model continua estrito: o `prepare!` do Repository compara cada campo
  com a coluna (o `check!` do boot já lê o schema) e só deixa de conferir na
  leitura o que o banco garante. O que o banco garante depende do dialeto
  (`dialect.enforces`):
  - obrigatório: só se a coluna é `NOT NULL` (os dois bancos impõem);
  - tipo: no PostgreSQL, o decoder da coluna já entrega a classe do campo (o
    boot recusa tipo incompatível, como hoje). No SQLite, sempre conferido:
    pela afinidade de tipo, uma coluna `integer` aceita texto gravado por
    fora;
  - `max:` de `String`: no PostgreSQL, só se a coluna é `varchar(n)` com
    `n <= max`. No SQLite, sempre conferido (ele ignora o `n`);
  - `precision:`/`scale:` de `BigDecimal`: no PostgreSQL, só se a coluna é
    `numeric(p, s)` com os mesmos limites. No SQLite, sempre conferidos (ele
    não impõe `p` nem `s`);
  - qualquer outra restrição do campo: sempre conferida.
  Os campos que sobram passam pelo mesmo `Check.value` de hoje, só eles, e
  um valor inválido levanta o mesmo `Boto::Model::Invalid` com o repository e
  o id. No PostgreSQL, uma tabela que garante tudo não roda nenhuma
  conferência por linha; no SQLite, o ganho fica no resto do `restore` (sem
  Hash, sem `**attrs`, sem array de erros), e as metas de leitura do bloco 0
  são medidas no PostgreSQL.
- A ordem das colunas do `SELECT` passa a ser a dos campos do model, então a
  linha entra no `restore` sem reordenar; os conversores do mapper (JSON,
  `Boto::Attachment`, `Boto::LocalTime`) rodam sobre a própria linha, sem
  copiar.
- O model não tem validação entre campos (só por campo e de relação), então
  conferir campo a campo equivale ao `initialize`. Um model que redefine o
  próprio `initialize` levanta no `compile!` (`Boto::Model::Invalid` de
  declaração), porque o `restore` pularia esse código; validação entre
  campos, se vier, entra pela DSL do model e o `restore` a chama.
- `input_names` do model vira um Set congelado: o `Check.unknown_keys` do
  `new` e do `with` (escrita) deixa de fazer `include?` num Array.
- O `boto check` avisa sobre campo obrigatório em coluna que aceita `NULL`
  (a leitura confere, mas o schema está mais frouxo que o model).

#### `update` num round trip

- Valida só os campos pedidos, com as conferências do `new` (chave
  desconhecida, tipo, restrições, obrigatório não nulo, relação passada como
  objeto virando a chave estrangeira). O resto do registro veio do banco e
  já é válido, e o model só tem conferências por campo: validar o pedido
  equivale a validar o registro inteiro.
- Grava só as colunas pedidas e o `updated_at`. Com `dialect.returning?`
  (PostgreSQL) é um `UPDATE ... RETURNING` com as colunas do model, montado
  pelo `restore`: 1 round trip. Sem ele (SQLite), o `UPDATE` e um `find`: os
  2 de hoje.
- Id inexistente: `nil`, como hoje. Vale também para entidade `Data`.
- Efeito além da velocidade: dois `update` concorrentes em campos diferentes
  do mesmo registro não se apagam mais. Hoje o segundo regrava o registro
  inteiro que leu antes do primeiro gravar.

### Depois do commit: `after_commit` e `after_rollback`

```ruby
class Pedidos::Orders::Pay < Boto::Operation
  repository :orders

  def call(id:)
    orders.transaction do
      order = orders.update(id, status: "paid")
      orders.after_commit { publish("orders", :paid, order.to_h) }
      orders.after_rollback { logger.warn("pagamento #{id} desfeito") }
      order
    end
  end
end
```

- `after_commit { }` e `after_rollback { }` no Repository (classe e
  instância) e no `Boto::Orm::Pool`. Registram no bloco da transação aberta
  na fiber, para aquele pool.
- O `after_commit` roda depois do `COMMIT` da transação de fora, na ordem
  em que foi registrado, já fora dela (então o `publish` funciona). Sem
  transação aberta, roda na hora.
- O `after_rollback` roda depois do `ROLLBACK`. Sem transação aberta, é
  ignorado (não há o que desfazer).
- Savepoint (`savepoint: true`) desfeito: roda os `after_rollback` dele e
  descarta os `after_commit` dele; a transação de fora segue.
- Erro num `after_commit`: os dados já estão gravados; os outros ganchos
  rodam e o primeiro erro sobe a quem chamou o `transaction`. Erro num
  `after_rollback`: os outros ganchos rodam, o erro do gancho vai ao log e
  sobe o erro original, que causou o rollback.
- Nos testes, `test_transaction` não conta como transação de fora: o
  `after_commit` roda quando a transação de dentro "commita" (como no Rails
  desde a 5), então o teste vê o efeito.

## Estrutura

Tudo na gem `boto-rb-data`.

- `lib/boto/orm/query/clauses.rb`: `distinct`, `groups`, `havings`,
  `joins` e `includes` no `Clauses`.
- `lib/boto/orm/query.rb`: passos `distinct`, `group`, `having`, `joins`,
  `includes`; `[]` com dois nomes.
- `lib/boto/orm/query/executing.rb`: finais `values`, `sum`, `average`,
  `minimum`, `maximum`, `last`.
- `lib/boto/orm/query/aggregating.rb`: monta o SQL de agregado e o Hash do
  `group` (novo, para o `Executing` não passar de ~100 linhas).
- `lib/boto/orm/query/compiler.rb` (e, se passar de ~250 linhas,
  `compiler/joins.rb` e `compiler/grouping.rb`): `DISTINCT`, `JOIN`,
  `GROUP BY`, `HAVING`, agregados e colunas qualificadas.
- `lib/boto/orm/query/expression/aggregate.rb` e
  `lib/boto/orm/query/join.rb` (`Join = Data.define(:kind, :table, :alias,
  :condition)`, com os cinco `kind`).
- `lib/boto/orm/query/joining.rb`: os cinco passos e a resolução de
  relação, Repository, tabela e apelido (módulo à parte para o `Query` não
  passar de ~100 linhas).
- `lib/boto/orm/unsupported.rb`: o erro de recurso que a versão do banco
  não tem.
- `lib/boto/orm/query/executor.rb` (pool) e
  `lib/boto/repository/query_executor.rb`: `values` e agregados, com os
  decoders das colunas pedidas (no Repository, um Hash membro -> decoder
  montado no boot).
- `lib/boto/repository/bulk_writing.rb` (`insert_many`, `update_many`,
  `delete_many`), `lib/boto/repository/upserting.rb` (`upsert`,
  `upsert_many`) e `lib/boto/repository/batches.rb` (corte por `max_binds` e
  a transação).
- `lib/boto/repository/write_sql.rb`: `insert_rows` e `upsert`.
- `lib/boto/repository/mapping/`: os índices únicos e as relações com a
  chave de join, lidos no boot.
- `lib/boto/orm/dialects/*`: `max_binds`.
- `lib/boto/orm/transaction.rb` e `lib/boto/orm/transaction/hooks.rb`: a
  fila de ganchos do nível da transação.
- `lib/boto/orm/pool/connections.rb`: a fila de espera e a entrega direta
  (`lib/boto/orm/pool/waiters.rb` se passar de ~100 linhas).
- Na `boto-rb` (core): `lib/boto/model/compiler.rb` gera o `restore`;
  `lib/boto/model.rb` guarda o `input_names` como Set.
- `lib/boto/repository/mapping/model_mapper.rb` e
  `lib/boto/repository/mapping/read_checks.rb` (novo): os campos que a
  leitura ainda confere, calculados no `prepare!`.
- `lib/boto/repository/model_writing.rb` e `lib/boto/repository/writing.rb`:
  o `update` que valida só o pedido e usa `RETURNING`.
- `boto check` (na `boto-rb-cli`): o aviso de obrigatório em coluna que
  aceita `NULL`.

## Fase do roadmap

3.0. A camada `Boto::Orm` (proposta 0071) ainda não saiu numa versão (está
no `Unreleased`; a 2.6.0 roda sobre o Sequel), então esta proposta não tem
caminho na 2.x. Pelo tamanho, o plano divide em cinco blocos que podem ser
entregues separados: (0) desempenho do que já existe (pool justo,
`restore`, `update` num round trip), primeiro, porque corrige os
`PoolTimeout` que a suíte reproduz sob carga e porque o `update_many` do
bloco 3 segue a validação só dos campos pedidos do `update`; (1) `values`,
`distinct`, agregados, `last`, `includes`; (2) `group`, `having` e os joins;
(3) escrita em lote e upsert; (4) `after_commit`/`after_rollback`. O bloco 0
muda a `boto-rb` (o `restore`), então sai com a versão das duas gems juntas,
como já acontece.

## Performance

- **Boot:** o Repository monta o Hash membro -> decoder, os índices únicos
  e as relações com as chaves de join. Os índices são leitura nova no boot: o
  `Boto::Orm::Schema` já sabe lê-los (`indexes(table)`, usado pelas
  migrations), mas o Repository só lê as colunas. Uma consulta a mais por banco no
  PostgreSQL (`pg_index`) e uma por tabela no SQLite (`PRAGMA index_list` e
  `index_info`), só para os repositories que usam o upsert, lidos no
  primeiro upsert de cada um (não no `prepare!`: no boot não se sabe quem
  vai chamar o upsert).
- **Consultas novas:** um Query por passo (como hoje), o SQL compilado e o
  resultado. `values` e agregados não criam entidade nem Hash por linha;
  `group` cria o Hash do resultado. O caminho de `all`/`first`/`count` sem
  os passos novos não muda: os campos novos do `Clauses` são `nil`/vazios
  congelados, e o compilador só os olha quando presentes (teste de alocação
  confere que `all` aloca o mesmo que antes).
- **Lote:** um statement por lote (do cache), um Array de binds por lote e,
  com model, uma instância por linha. Testes de alocação: alocações por
  linha constantes e consultas = lotes.
- **Ganchos:** sem `after_commit`/`after_rollback` registrado, a
  transação não aloca a fila (criada no primeiro registro).
- **Round trips por chamada** (o que mais pesa no PostgreSQL): `values`, os
  agregados e `last`, 1; `insert_many` e `delete_many`, 1 por lote;
  `update_many`, 1 por lote e forma no PostgreSQL e 1 por linha no SQLite;
  `upsert`, 1 no PostgreSQL e 2 no SQLite;
  mais o `BEGIN`/`COMMIT` quando há mais de um statement. O teste de cada
  método confere o número de statements pelo `pool.instrument`.
- **Conexão segura durante o lote:** a transação de um lote grande prende uma
  conexão do pool pelo tempo do lote. Com o pool justo do bloco 0, quem
  espera é atendido na ordem, mas a vaga segue presa; o guia recomenda lotes
  grandes fora do caminho do request (worker).
- **Medição:** com a suíte `benchmarks/orm`, antes e depois, no micro e na
  concorrência. As operações novas entram no catálogo dela
  (`Operations`) com o equivalente de cada ORM: `values` contra
  `select_map` (Sequel) e `pluck` (ActiveRecord), `sum` contra `sum` nos
  dois, `insert_many` contra `multi_insert` (Sequel) e `insert_all`
  (ActiveRecord), `upsert_many` contra `insert_conflict.multi_insert` e
  `upsert_all`, `update_many` contra
  um `update` por linha numa transação (os dois não têm lote equivalente). O
  `benchmarks/repository_allocations.rb` segue como conferência rápida em
  SQLite.
- **Metas do bloco 0**, na suíte, contra a rodada de 2026-12-15:
  - Pool: com 25 e 100 workers e pool de 10, nenhum `PoolTimeout` em 60 s,
    todo worker com operações (mínimo > 0 em "ops por worker") e latência
    máxima na ordem da fila (dezenas de ms, não 5 s); com 10 workers, sem
    disputa, throughput igual ao de hoje (até 5% de diferença).
  - Leitura: `where_100` com no máximo 620 objetos (as 504 da etapa `rows`
    mais um model por linha) e p50 até 20% acima da etapa `rows`, numa
    tabela que garante todos os campos; `find` sem objeto a mais.
  - `update`: 1 statement no PostgreSQL e menos alocações que os 43 de hoje.
- **Metas:** `values(:id)` em 100 linhas aloca menos que a etapa `rows` da
  suíte (504 objetos, nove colunas); `insert_many`, `update_many` e
  `upsert_many` com alocações por linha constantes e abaixo de um `create`
  (35 objetos) por linha; `all`, `first` e `count` sem os passos novos sem
  nenhuma alocação a mais. Regressão em qualquer uma barra o bloco.

## Segurança

- Todo nome de coluna, tabela e relação passa pelo `resolve`/mapper (Symbol
  ou membro conhecido) e é citado pelo dialeto; todo valor vai por bind,
  inclusive no `having`, no `on:` do pool e no upsert. O `sql(...)` cru
  continua sendo a única porta para SQL do usuário, como hoje.
- `unique_by:` conferido contra os índices reais: um upsert não vira um
  insert duplicado silencioso.
- Corte por `max_binds` evita estourar o limite do banco.
- Ganchos rodam fora da transação, na mesma fiber: não seguram a conexão.

## Compatibilidade

Entra na 3.0, junto com a camada `Boto::Orm`, que ainda não saiu. Os
blocos 1 a 4 são só acréscimos a ela. O bloco 0 não muda nenhuma
assinatura, mas muda comportamento observável, cada um com uma linha no
CHANGELOG: o pool atende na ordem de chegada; o `update` grava só as colunas
pedidas (um trigger ou um log de auditoria passa a ver só elas) e devolve o
registro como o banco o gravou; um campo obrigatório numa coluna que aceita
`NULL` ganha aviso no `boto check`; um model que redefine o `initialize`
passa a levantar no boot (**BREAKING**, no guia "Upgrading to 3.0"). CHANGELOG
(`Unreleased`, boto-rb-data), um item por bloco. Site, nas duas línguas: o
guia de dados (consultas, lote, upsert, ganchos de transação) e a
referência do `Boto::Orm::Query` e do `Boto::Repository`; o guia
"Upgrading to 3.0" ganha a tabela "do Sequel/ActiveRecord para o Boto"
com `pluck` -> `values`, `insert_all` -> `insert_many` (que levanta na
duplicata, sem o `DO NOTHING` do Rails), o `update_all` do Rails ->
`query.where(...).update(...)` e os outros nomes. O `boto check` ganha só o
aviso de obrigatório em coluna que aceita `NULL`.

## Testes planejados

Em SQLite e PostgreSQL (o PostgreSQL no job da CI que já tem banco).

- `values`: plano e pares, com `where`/`order`/`limit`, decodificado no
  Repository, cru no pool, coluna desconhecida e sem nomes levantam.
- `distinct`: com `values` e com `count`.
- Agregados: tipos (`BigDecimal`, `Time`, `Float`), tabela vazia (`0` e
  `nil`), `sum` em coluna de texto recusado, `limit` ignorado.
- `last`: inverte várias ordens, padrão `id desc`, sem `id` levanta, com
  `limit` ou `offset` levanta, `includes:`.
- `includes` como passo: soma com o da chamada, pool recusa.
- `group`/`having`: Hash com um e dois nomes, `count` agrupado, `having`
  com cada agregado, `order` por agregado, `all` com `group` levanta,
  `having` sem `group` levanta.
- Joins: os cinco tipos pela relação e pela forma geral, no Repository e
  no pool; `belongs_to` e `has_many`; auto-join com `as:` (e sem `as:`
  levanta); `on:` com apelido de join anterior; coluna ligada em `where`,
  `values`, `group` e agregados (`[:apelido, :membro]`; um `query[...]` ali
  levanta); nomes iguais nas duas tabelas;
  `left_joins` com `null` para achar órfãos; `right_joins`/`full_joins`
  recusando `all`; `cross_joins` com `on:` recusado; relação desconhecida,
  apelido repetido, coluna ligada sem join; SQLite abaixo da 3.39 (versão
  injetada) levanta `Unsupported`.
- Lote: os casos de `insert_many`/`update_many`/`delete_many` (formas,
  timestamps iguais, id inexistente, vários lotes com `max_binds` baixo
  injetado, violação desfaz tudo, model com tipo inválido não grava nada,
  `update_many` sem `SELECT` antes).
- Upsert: insere e atualiza, `unique_by` composto, `update:` limitado,
  `update: []` levanta, `created_at` preservado no conflito, índice
  inexistente levanta, `upsert` devolve a entidade; índices únicos lidos nos
  dois bancos.
- Ganchos: ordem, rodam depois do commit (o `publish` dentro funciona),
  rollback roda só o `after_rollback`, savepoint desfeito, sem transação,
  erro num gancho, dentro de `test_transaction`.
- Alocação: `all` sem os passos novos igual a antes; `values(:id)` menor
  que `all`; lote por linha constante; transação sem gancho sem fila.
- Pool: entrega na ordem de chegada com fibers e com threads; quem chega
  com alguém esperando não passa na frente; timeout no mesmo instante da
  entrega não perde a conexão; conexão morta na devolução acorda o próximo
  para abrir outra; sem disputa, nenhuma alocação a mais (teste de alocação);
  com 100 fibers e pool 2, todos completam (`sleep` curto, como as regras de
  teste de concorrência permitem).
- `restore`: grava por posição e congela; os campos que o schema garante não
  são conferidos (coluna `NOT NULL`, `varchar(n)`, `numeric(p, s)`) e os
  outros são (`text` com `max:`, coluna que aceita `NULL` em campo
  obrigatório, restrição sem equivalente no schema), levantando o mesmo
  `Invalid` com o id; no SQLite, tipo, `max:` e `precision:`/`scale:`
  conferidos mesmo com `varchar(n)` e `numeric(p, s)` (texto gravado por
  fora numa coluna `integer`, string maior que o `n`); relações do `includes`; `LocalTime`, JSON e
  `Attachment` convertidos; `new` segue validando tudo.
- `update`: valida só o pedido (chave desconhecida, tipo, restrição, `nil`
  em obrigatório levantam sem SQL); grava só as colunas pedidas e o
  `updated_at`; 1 statement no PostgreSQL e 2 no SQLite; id inexistente
  devolve `nil`; dois `update` concorrentes em campos diferentes preservam
  os dois valores.
- `boto check`: avisa sobre obrigatório em coluna que aceita `NULL`.
- Statements: `update_many` no PostgreSQL com 1 por lote e forma (casts
  conferidos com `integer`, `bigint`, `numeric`, `timestamp`, `json` e
  `NULL`); `upsert` com 1 no PostgreSQL e 2 no SQLite.
- Suíte `benchmarks/orm`: as operações novas no catálogo, conferidas
  (resultado certo) contra Sequel e ActiveRecord antes de medir.

## Alternativas descartadas

- Não revalidar nada na leitura: rápido, mas um dado gravado por fora (outro
  sistema, SQL à mão) que fere uma restrição do model sairia como um model
  válido. Conferir só o que o schema não garante dá a mesma velocidade numa
  tabela bem declarada sem abrir mão da garantia.
- Revalidar na leitura só em development e test: o dado ruim aparece em
  produção, onde a diferença de comportamento esconderia o problema.
- Conversão preguiçosa no acesso ao atributo (como o ActiveRecord): o model é
  imutável e congelado no `initialize`; adiar quebraria o `frozen?` e
  espalharia o custo e os erros pelo código que lê o campo.
- Pool justo como opção (`fair: true`): a injustiça só aparece sob carga, e
  ninguém ligaria a opção antes de ver o `PoolTimeout` em produção.
- Pool com `ConditionVariable` no lugar de uma fila por espera: o `signal`
  não garante a ordem nem impede quem chega de passar na frente.
- `update` com `RETURNING` lendo o registro antes para validar: mantém os 2
  round trips que a mudança quer cortar.

- `pluck` como nome: o builder segue o vocabulário do SQL (`select`,
  `where`, `order`), não o do Rails.
- Liberar `select` parcial no Repository com entidades parciais: quebraria a
  garantia de que a entidade está sempre completa.
- `values` sempre com Array de Arrays: o caso comum (ids) pediria `flatten`
  em toda chamada.
- `joins` com SQL em string (`joins("JOIN ...")`): abre injeção e esconde o
  nome das colunas do `resolve`; o `sql(...)` já cobre o caso raro.
- `joins(type: :left)` num método só: cinco nomes curtos leem melhor e
  seguem o `left_joins` que quem vem do Rails já conhece.
- `NATURAL JOIN` e `USING`: escondem por quais colunas a tabela liga; o
  `on:` (ou a relação) deixa explícito.
- `LATERAL`: não existe no SQLite; o `sql(...)` cobre no PostgreSQL.
- Simular `RIGHT`/`FULL` no SQLite antigo com `UNION`: muda a forma do SQL
  e os binds; o erro com a versão é mais honesto.
- `DISTINCT` automático no `joins` de `has_many`: muda o resultado em
  silêncio e custa no banco quando não é preciso.
- `insert_many`/`upsert_many` devolvendo entidades: pediria `RETURNING *` em
  cada lote ou uma releitura; a contagem cobre a importação.
- `update_many` com `CASE` num SQL só: cresce com o número de linhas vezes
  colunas e o PostgreSQL não usa o índice tão bem quanto no `FROM (VALUES
  ...)`. O `FROM (VALUES ...)` só ficou possível com o cast tirado do schema;
  no SQLite não compensa.
- `upsert` sempre relendo a entidade: um round trip a mais no PostgreSQL, que
  já tem `RETURNING` (o `create` usa o mesmo `dialect.returning?`).
- `insert_all`, `update_all`, `delete_all` e `upsert_all` como nomes: no
  Rails o `update_all` é um UPDATE em conjunto sobre um `where`, o
  `delete_all` não recebe argumento e o `insert_all` ignora duplicatas. Os
  mesmos nomes com outro sentido enganariam quem vem do Rails; o `_many`
  diz "várias linhas, cada uma com os seus dados".
- `upsert` sem `unique_by:` (deduzido do índice único): com mais de um
  índice, o conflito escolhido seria um palpite.
- Callbacks no model (`after_commit` declarado na classe, como no Rails):
  o Repository não tem callbacks; o gancho fica perto de quem o agenda.
- `publish` que se adia sozinho até o commit: mudaria o contrato do
  `publish` (hoje recusado em transação); o `after_commit` deixa explícito.
