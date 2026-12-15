# 0071: `boto-rb-orm`, a camada de banco do Boto no lugar do Sequel

Status: implementada; emenda de 2026-12-14 (a camada vai para dentro da
`boto-rb-data`) implementada

## Emenda (2026-12-14): a camada de banco dentro da `boto-rb-data`

A `boto-rb-orm` sai como gem e o código dela passa a viver na
`boto-rb-data`, com o mesmo namespace `Boto::Orm`
(`gems/boto-rb-data/lib/boto/orm/`). A API desta proposta não muda: quem
usa `Boto::Orm.connect`, `pool.query`, `Boto::Orm::Error` ou
`Boto::Orm::Decoder` segue igual; só o `require "boto/orm"` isolado deixa
de existir (vale o `require "boto/database"`).

**Por quê.** A separação foi decidida para o management-ui usar a camada
sem puxar o Repository, e isso não aconteceu: o management-ui depende da
`boto-rb-data` (usa o `Migrator` e o `Connections`), e o único gemspec que
declara a `boto-rb-orm` é o da `boto-rb-data`. A gem também não isola uma
dependência opcional (`pg` e `sqlite3` ficam fora dos dois gemspecs, como
antes). Ela nunca foi publicada (sai na 3.0, ainda sem tag): juntar agora
não quebra ninguém e tira uma gem do release (versão, CI, trusted
publisher no RubyGems).

**O que fica.** As camadas continuam separadas por pasta e namespace:
`Boto::Orm` não usa nada do core nem do Repository (um teste confere), e os
testes de alocação do pool, do adapter e do compilador seguem com ela. Se
um dia alguém precisar da camada sem o Repository, separar de novo é mover
a pasta.

**Compatibilidade.** Nenhuma para quem está na 2.x: a `boto-rb-orm` nunca
saiu. No CHANGELOG da 3.0, a linha da gem nova vira uma linha da
`boto-rb-data` (a camada de banco própria dentro dela).


## Problema

A `boto-rb-data` depende do Sequel para quatro trabalhos: conexão e pool
(`Sequel.connect` com a extensão de fibers), montagem do SQL do
`Boto::Repository` (`dataset.where/order/insert/update/delete`), migrations
(`Sequel::TimestampMigrator`, `create_table`/`alter_table`) e leitura do
schema (`db.schema`, `db.tables`, para o `TypeCatalog`). Isso custa:

- **Performance:** o Repository já conhece tabela, colunas e tipos no boot,
  mas cada `find` monta um dataset novo, gera o SQL de novo e converte a
  linha duas vezes (Sequel, depois o `ModelMapper`).
- **Async:** o pool de fibers do Sequel é opaco. A telemetria responde
  `in_use: nil` (`Metrics::DatabasePool`), e o pool não diz quantas fibers
  esperam por conexão.
- **Dependência e API vazada:** o escape hatch `query { |dataset| }` entrega
  um `Sequel::Dataset` ao usuário (o `taskboard` usa `Sequel.ilike`), e os
  erros, o `transaction(**options)` e o `Connections.for` falam Sequel. Fora
  da `boto-rb-data`, o `SqlStore` do management-ui e a telemetria também
  usam o Sequel direto.
- **Base para ORM:** associações além do `includes`, scopes e joins pedem um
  query builder que o Boto controle.

## API pública

O que o usuário escreve hoje continua igual, menos o bloco do `query`.

### Repository (sem mudança)

```ruby
class Pedidos::OrderRepository < Boto::Repository
  entity Pedidos::Order
  table :orders
end

OrderRepository.find(1, includes: :items)
OrderRepository.where(status: "open", order: :created_at, limit: 20)
OrderRepository.create(customer_id: 3, total: BigDecimal("10.50"))
OrderRepository.transaction { ... }
```

### `query`: um builder no lugar do bloco (muda)

O `query` (privado no Repository, como hoje) deixa de receber bloco e
devolve um builder, `Boto::Orm::Query`, da tabela da entidade. As chamadas
se encadeiam (`where`, `order`, `limit`...) e um método final executa o SQL
e devolve as entidades. Colunas são conferidas contra a entidade (como já faz
o `where`); valores sempre vão como bind.

```ruby
class Tasks::CardRepository < Boto::Repository
  entity Tasks::Card
  table :cards

  def search(board_id:, text:, column_id: nil)
    cards = query.where(board_id:)
    cards = cards.where(column_id:) if column_id
    cards.where(cards[:title].contains(text) | cards[:description].contains(text))
         .order(:position, :id)
         .all
  end

  def overdue(now:)
    cards = query
    cards.where(cards[:due_at] < now).where(done: false).order(cards[:due_at].desc).all
  end

  def open_count(board_id) = query.where(board_id:, done: false).count
end
```

Cada passo devolve um builder novo e não muda o anterior, então um builder
parcial pode ser guardado e reaproveitado sem um vazar filtro no outro. Nada
vai ao banco até o método final.

Passos do builder:

| Método | SQL |
|---|---|
| `where(campo: valor)` | `=`; Array vira `IN`, Range vira `BETWEEN`/`>=`, `nil` vira `IS NULL` |
| `where(expr)` | expressão montada com `q[:col]` |
| `q[:col] == / != / < / <= / > / >=` | comparação com bind |
| `q[:col].in(list)`, `.null`, `.not_null` | `IN`, `IS NULL`, `IS NOT NULL` |
| `q[:col].like(p)`, `.ilike(p)` | padrão do usuário (escape com `\`) |
| `q[:col].contains(t)`, `.starts_with(t)` | `ILIKE` com `%`/`_` escapados pelo Boto |
| `a \| b`, `a & b`, `!a` | `OR`, `AND`, `NOT` |
| `order(:a, q[:b].desc)`, `limit`, `offset` | `ORDER BY`, `LIMIT`, `OFFSET` |
| `q.sql("lower(title) = ?", valor)` | fragmento cru, só com binds `?` |

Métodos finais (os únicos que vão ao banco):

| Método | Devolve |
|---|---|
| `all(includes: nil)` | Array de entidades, pelo `mapper` do Repository |
| `first(includes: nil)` | a primeira entidade ou `nil` (põe `LIMIT 1`) |
| `count` | Integer (`SELECT COUNT(*)`, ignora `order`/`limit`) |
| `exists?` | boolean (`SELECT 1 ... LIMIT 1`) |
| `delete` | número de linhas apagadas; recusa builder sem `where` |
| `update(campo: valor)` | número de linhas alteradas; recusa builder sem `where` (adendo abaixo) |
| `to_sql` | `[sql, binds]`, sem executar (testes e depuração) |

Fora de um Repository (management-ui), `pool.query(:tabela)` devolve o
mesmo builder, e os finais devolvem hashes no lugar de entidades.

**Adendo (implementação, task 17): `update` no builder.** Os exemplos
mostraram duas escritas que o Repository não cobria sem o Sequel: a
atualização condicional (só uma de duas rotações de token vence) e o
incremento atômico (contador de versão por canal). O builder ganha o final
`update`, com a mesma regra do `delete` (recusa sem `where`), e a coluna
ganha `+` e `-` para o valor relativo à própria coluna:

```ruby
class Tickets::RefreshTokenRepository < Boto::Repository
  # Só a primeira de duas rotações concorrentes altera a linha (1, depois 0).
  def consume(id, at) = query.where(id:, used_at: nil).update(used_at: at)
end

class Tickets::ChannelVersionRepository < Boto::Repository
  def next_version(name)
    versions = query.where(name:)
    versions.update(version: versions[:version] + 1)
    current(name)
  end
end
```

- Um `UPDATE ... SET ... WHERE ...` só, com os valores como bind; `+`/`-`
  aceitam só número (`"version" = "version" + ?`).
- Num Repository, as colunas passam pela mesma conferência do `update` por
  id (membro da entidade, sem `id`/`created_at`) e o `updated_at` entra
  sozinho quando a entidade o tem.
- Devolve o número de linhas alteradas; não monta entidades.
- O SQL de cada forma é compilado por chamada (sem cache), como o `delete`.

### Métodos do Repository sem `self.` (muda a escrita, não a chamada)

Os métodos próprios de um Repository passam a ser escritos como métodos
comuns (`def search`), sem `self.`. Quem chama segue igual, pela classe:

```ruby
Tasks::CardRepository.search(board_id: 1, text: "bug")
Tasks::CardRepository.open_count(1)
```

Dentro deles, `query`, `find`, `where`, `create`, `transaction` e os outros
métodos do Repository estão à mão, como hoje. Um método privado segue
privado:

```ruby
class Tasks::CardRepository < Boto::Repository
  entity Tasks::Card
  table :cards

  def open_count(board_id) = open_cards(board_id).count

  private

  def open_cards(board_id) = query.where(board_id:, done: false)
end

Tasks::CardRepository.open_cards(1) # NoMethodError (privado)
```

Como funciona: cada Repository tem uma única instância, sem estado e
congelada, criada no `bind!` do boot (ou no primeiro uso, nos testes sem
app). Os métodos de `Reading`, `Writing` e `ModelWriting` passam de
`extend` para `include`, e cada método público definido na classe
(`method_added`) ganha um método de classe que repassa à instância com
`public_send`. Os `find_by_<campo>` gerados seguem o mesmo caminho. A
configuração (`entity`, `table`, `mapper`, os `Statement`s) continua na
classe; a instância só a lê.

O `def self.metodo` de hoje continua funcionando (é um método de classe
comum, e `query` e os outros seguem disponíveis na classe). O gerador
`boto g repository`, o site e os exemplos passam a usar só a forma nova.

### `repository` e `repositories` em operations, endpoints e middlewares (novo)

Hoje quem usa um Repository escreve o nome completo
(`Scheduling::PartnerRepository.find`), porque as classes são escritas no
estilo compacto (`class Scheduling::Demo::Seed`) e o Ruby não acha a
constante pelo escopo. Uma declaração no topo da classe cria um método
privado com o nome curto:

```ruby
class Tasks::Cards::Archive < Boto::Operation
  repositories :card_repository, :board_repository, :column_repository

  def call(id:)
    card = card_repository.find!(id)
    board_repository.touch(card.board_id)
    card_repository.update(id, archived: true)
  end
end

class Tasks::Boards::Show < Boto::Endpoint
  get "/boards/:id"
  param :id, Integer
  returns BoardSchema
  repository :board_repository

  def call(id:) = board_repository.find!(id, includes: :columns)
end
```

- **Duas formas, a mesma regra:** `repository :card_repository` declara
  um; `repositories :card_repository, :board_repository` declara vários
  numa linha. Repetir um nome (nas duas formas ou entre elas) para o boot.
- **Como acha:** o nome vira a constante pelo inflector do Zeitwerk, sob o
  namespace do projeto: `:card_repository` -> `Tasks::CardRepository`. Sem
  regra de plural: o nome é o do arquivo
  (`src/repositories/card_repository.rb`). O método gerado tem o mesmo nome
  (`card_repository`).
- **Forma explícita:** `repository :archived_cards,
  Tasks::Archive::CardRepository` dá qualquer nome a um Repository do
  projeto, inclusive em subpasta. Só no singular.
- **Quando confere:** no boot, depois do carregamento, o `:database`
  resolve todas as declarações e para o boot com
  `Boto::Repository::UnknownRepository` (constante que não existe, que não é
  um Repository ou que é de outro projeto) ou `NameConflict` (o nome colide
  com um método da classe ou um `param` do endpoint). Sem app (teste
  chamando a operation direto), resolve no primeiro uso, com os mesmos
  erros.
- **Onde existe:** `Boto::Operation`, `Boto::Endpoint` e `Boto::Middleware`.
  Nunca em `Boto::View` nem `Boto::Component` (a `ViewLayer` já proíbe
  repository na view).
- **Onde mora:** a `boto-rb-data` inclui o módulo
  `Boto::Repository::Accessors` nessas três classes do core quando é
  carregada; o core não passa a conhecer o Repository.

O nome completo segue funcionando.

### Transações

```ruby
OrderRepository.transaction(isolation: :serializable) { ... }
OrderRepository.transaction(savepoint: true) { ... }   # aninhada com SAVEPOINT
```

Só `isolation:` (`:read_committed`, `:repeatable_read`, `:serializable`) e
`savepoint:`; outra chave levanta `ArgumentError`. O `test_transaction` e a
marca de fiber do `concurrently`/`publish` não mudam.

### `database.yml` e Botofile (sem mudança)

URLs `sqlite://` e `postgres://`/`postgresql://`, os campos e as opções do
PostgreSQL de hoje. `mysql://`, `mysql2://` e `trilogy://` passam a ser
recusados no boot com mensagem própria.

### Para gems do Boto (não para o usuário final)

```ruby
pool = Boto::Orm.connect("postgres://...", size: 10)   # o :database faz isso
series = pool.query(:boto_monitor_series)
series.where(service:).where(series[:minute] >= from).order(:minute).all
pool.execute("VACUUM")
pool.transaction { ... }
pool.stats              # { size: 10, in_use: 3, waiting: 0 }
pool.schema.columns(:orders) # [Boto::Orm::Column(name:, type:, db_type:, null:, default:, primary_key:)]
pool.instrument { |sql, seconds| ... }  # o QueryHook do :telemetry
```

## Estrutura

Gem nova `gems/boto-rb-orm/` (`Boto::Orm`), sem depender do core
(`boto-rb`); a `boto-rb-data` passa a depender dela no lugar do `sequel`.
(Emenda de 2026-12-14: a pasta vai para `gems/boto-rb-data/lib/boto/orm/`,
sem gem própria; veja a emenda no começo.)
`sqlite3` e `pg` ficam fora do gemspec, como hoje: o projeto declara o driver
no próprio Gemfile.

```
gems/boto-rb-orm/lib/boto/
├── orm.rb                    # Boto::Orm.connect
└── orm/
    ├── pool.rb               # checkout por fiber, fila com timeout, stats
    ├── adapters/
    │   ├── sqlite.rb         # driver sqlite3, PRAGMAs (foreign_keys, WAL)
    │   └── postgres.rb       # driver pg, exec_params (coopera com o fiber scheduler)
    ├── dialects/
    │   ├── sqlite.rb         # aspas, binds ?, ILIKE -> LIKE, tipos DDL
    │   └── postgres.rb       # aspas, binds $n, RETURNING, tipos DDL
    ├── query.rb              # builder imutável
    ├── query/expression.rb   # q[:col], operadores, | & !
    ├── query/compiler.rb     # Query -> [sql, binds] pelo dialeto
    ├── statement.rb          # SQL compilado uma vez (os caminhos quentes do Repository)
    ├── transaction.rb        # conexão presa à fiber, savepoints, isolation
    ├── schema.rb             # tables, columns (Column), indexes
    ├── ddl.rb                # create_table/alter_table/add_index -> SQL
    ├── decoder.rb            # texto do driver -> Time/Date/BigDecimal/JSON
    ├── instrumentation.rb    # assinantes de (sql, segundos)
    └── errors.rb             # Error, ConnectionError, UniqueViolation, ForeignKeyViolation, NotNullViolation
```

Na `boto-rb-data`, as peças trocam o Sequel pela `Boto::Orm` mantendo os
nomes: `Repository::Reading`/`Writing` (com `Statement`s montados no
`table`/`entity`), `Database::Connections` (guarda `Boto::Orm::Pool`),
`Database::QueryHook` (assina o `instrument`), `Repository` (instância única
e repasse dos métodos públicos pela classe, `Reading`/`Writing` de `extend`
para `include`), `Repository::Accessors` (`repository` e `repositories`), `Database::Migrator` (mesma
tabela `schema_migrations(filename)`, então bancos já migrados seguem como
estão), `Migration::Recorders` (escrevem no `Ddl`), `TypeCatalog` (lê
`Boto::Orm::Column`) e `Plugins::Database`. Saem
`Migration::TimestampMigrator` e a extensão de fibers do Sequel.

Fora dela: `Metrics::DatabasePool` (telemetria) lê `pool.stats`; o
`SqlStore` do management-ui usa `pool.query`; o `boto db` e o
`MigrationBlueprint` do CLI trocam `Sequel` por `Boto::Orm`, e o
`RepositoryBlueprint` gera métodos sem `self.`.

## Fase do roadmap

Abre a 3.0. Os recursos de ORM sobre o builder (joins por relacionamento,
scopes nomeados, `has_many through:`) ficam numa proposta seguinte, já sem
Sequel no caminho.

## Performance

- **Boot:** cada Repository compila os `Statement`s de `find`, `create`,
  `update` e `delete` (SQL e lista de colunas), e o decoder de cada coluna
  sai do `ModelShape`. O `check_repositories` lê o schema uma vez por tabela.
- **Por request:** `find` vira um `Statement` pronto + um Array de binds +
  uma chamada ao driver; a linha vai do resultado do driver ao `mapper.build`
  sem hash intermediário do Sequel. `where`/`query` compilam o `Query` (sem
  cache nesta proposta: medir antes).
- **Métodos sem `self.`:** os repasses são definidos uma vez, quando o
  método é declarado; por chamada, só um `public_send` a mais, sem
  `method_missing` nem instância nova.
- **`repository`/`repositories`:** resolvido uma vez no boot; o método gerado só
  lê uma constante guardada na classe.
- **Pool:** checkout é um `Fiber[]` + uma fila; dentro de `transaction` a
  fiber reusa a conexão sem voltar à fila.
- **SQLite** segue bloqueando o reactor durante a chamada (igual hoje); o
  `pg` cede a vez pelo fiber scheduler.
- **Medição:** cenário novo em `benchmarks/` (find, where com 20 linhas,
  create) contra o Sequel atual, em SQLite e Postgres. A troca só entra se
  não regredir em nenhum; o número vai para o CHANGELOG.

## Segurança

- **Valores sempre por bind.** O builder não tem `literal`; o único SQL cru
  é `q.sql(fragmento, *binds)` e o `execute` das migrations, ambos escritos
  pelo dev, nunca montados com dado do request.
- **Identificadores** sempre com aspas pelo dialeto e, no Repository,
  conferidos contra a entidade (`mapper.member`) antes de virar coluna, como
  hoje. Um filtro ou `order` vindo do request não escolhe coluna fora do
  model.
- **`contains`/`starts_with`** escapam `%`, `_` e `\` (o `taskboard` faz à
  mão hoje).
- **Erros** de constraint viram `UniqueViolation`/`ForeignKeyViolation`
  só com o nome da entidade; a mensagem do driver (que pode trazer o valor)
  não sobe. URL mascarada no `inspect` e nos erros de conexão, como hoje.
- **`repository`/`repositories`** só acha Repositories do próprio projeto; a forma
  explícita com classe de outro projeto para o boot, como o isolamento já
  faz.
- **Pool** com `checkout_timeout:` (5 s por padrão): esgotado, levanta
  `Boto::Orm::PoolTimeout` (vira 503) no lugar de deixar a fiber presa.

## Compatibilidade

Major (3.0.0):

- `query { |dataset| }` sai: o `query` não aceita bloco (levanta
  `ArgumentError` apontando o guia de migração) e devolve o builder, que
  termina em `all`/`first`/`count`. Código com `Sequel.*` ou métodos do
  dataset quebra.
- `transaction(**options)` aceita só `isolation:` e `savepoint:`.
- MySQL sai (hoje é aceito pelo Sequel, com o aviso de driver bloqueante).
- `Boto::Database::Connections.for` devolve `Boto::Orm::Pool`; o
  `Sequel::Database` some de toda API.
- A opção `logger:` do `:database` sai (o `:telemetry` e o
  `instrument` cobrem).

Os métodos de Repository sem `self.` e o `repository`/`repositories` não quebram
nada: o `def self.` e o nome completo seguem valendo. Uma operation que já
tenha um método com o mesmo nome só falha se declarar o `repository`.

Transição na 2.7: o `boto check` avisa sobre `Sequel` no código dos
projetos e sobre URL de MySQL, apontando esta proposta. CHANGELOG: gem nova,
a lista acima em "Breaking" e o resultado do benchmark. O site ganha a
página do query builder (en e pt-BR) e o guia de migração 2.x -> 3.0.

## Testes planejados

- **Contrato do adapter:** a mesma suíte roda em SQLite (sempre) e em
  Postgres (job da CI com serviço `postgres`, pulado localmente sem
  `BOTO_TEST_POSTGRES_URL`): tipos de ida e volta (Time UTC, Date,
  BigDecimal com escala, JSON, boolean), erros de constraint, savepoint,
  isolation, rollback.
- **Compiler:** `Query#to_sql` -> `[sql, binds]` por dialeto, sem banco
  (tabela de casos, incluindo escape de LIKE e aspas em identificador com
  `"`), e um builder parcial reaproveitado em dois ramos sem um mudar o
  outro.
- **Pool:** fibers concorrentes com `Async`, timeout, conexão presa na
  transação, `stats`, desconexão no `stop`.
- **Migrator:** banco migrado pelo Sequel (fixture com `schema_migrations`)
  segue sem rodar nada de novo; `up`/`down`/`status` como hoje.
- **`boto-rb-data`:** a suíte atual passa sem mudar asserções (é a
  especificação); só os testes do `query` são reescritos.
- **Métodos sem `self.`:** método público chamado pela classe, com
  argumentos posicionais, nomeados e bloco; privado recusado pela classe;
  `def self.` ainda funciona; `find_by_<campo>`, `query` e `transaction`
  dentro do método; instância congelada; subclasse de um Repository herda os
  repasses.
- **`repository`/`repositories`:** acha pelo nome do arquivo; várias numa
  linha; nome repetido; forma explícita com subpasta; constante que falta,
  que não é Repository e de outro projeto param o boot; colisão com
  método e com `param`; resolve sem app no primeiro uso; o método é
  privado; não existe em view nem componente; subclasse herda.
- **Exemplos:** os cinco de `examples/` passam no smoke; `taskboard` migra
  o `search`.
- **Benchmark** com gate na CI.

## Fora de escopo

- Joins, scopes e associações novas (próxima proposta).
- MySQL (talvez depois com `trilogy`, que não bloqueia).
- Cache de SQL do `Query` e prepared statements no servidor do Postgres
  (depois do benchmark).
- Réplicas de leitura e sharding.

## Alternativas descartadas

- **Manter o Sequel:** pool opaco, API vazada ao usuário e sem como
  compilar o SQL no boot.
- **ActiveRecord:** estado global, pesado, e a mesma dependência grande.
- **ROM:** roda sobre o Sequel.
- **Reescrever dentro da `boto-rb-data`:** descartada no começo (misturaria
  driver com Repository; a gem separada serviria ao management-ui sem puxar
  o Repository) e adotada na emenda de 2026-12-14, com as camadas separadas
  por pasta: o management-ui acabou dependendo da `boto-rb-data`.
- **Repository como instância injetada (`CardRepository.new.search`):**
  mudaria toda operation que chama um Repository, por um ganho só de escrita.
- **`method_missing` na classe para achar o método:** custa a cada chamada e
  engana o `respond_to?`; o repasse definido no `method_added` não tem custo
  de busca.
- **`repository(:card_repository)` sem declarar:** erro de nome só na chamada, e o
  boot não sabe quem usa qual Repository.
- **Container de injeção de dependência:** o Repository não tem estado nem
  escopo por request; um registro resolvido por chamada alocaria mais que a
  constante resolvida no boot.
- **Todo Repository como método automático:** colide com métodos e params
  sem o dev ter escrito nada.
- **Achar pela tabela (`:cards`):** nome mais curto, mas esconde que é um
  Repository e quebra com duas classes na mesma tabela.
- **`repositories` com forma explícita (hash de nome para classe):** a
  linha volta a ficar longa; a forma explícita fica no singular.
- **`query` com bloco (como hoje):** o builder encadeado se guarda,
  compõe e testa (`to_sql`) sem bloco, e o método final deixa explícito
  quando o banco é chamado.
- **Builder mutável com `build`:** um passo mudaria o builder guardado por
  outro método; o imutável evita esse vazamento de filtro.
- **Só SQL com binds no `query`:** sem builder, a próxima proposta de ORM
  não teria base.
- **Suportar MySQL já:** dobra dialeto e testes para um banco cujo driver
  comum bloqueia o reactor.
