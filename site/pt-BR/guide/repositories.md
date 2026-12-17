---
title: Repositórios
parent: Guia
lang: pt-BR
permalink: /guide/repositories/
nav_order: 9.2
---

# Repositórios

Um repositório é a única porta entre um projeto e o banco dele. Cada um é uma
subclasse de `Boto::Repository` em `src/repositories/`, ligada a uma entidade
e a uma tabela; endpoints e operations nunca escrevem SQL, chamam o
repositório. Ele vem na gem `boto-rb-data` e roda sobre a camada de banco
[`Boto::Orm`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-data/lib/boto/orm), que mora na mesma gem.

```ruby
class Catalogo::ProductRepository < Boto::Repository
  entity Catalogo::Product
  table :products
end
```

- **`entity`** é um [`Boto::Model`]({{ '/guide/database/' | relative_url }}#models)
  ou uma classe `Data`. As linhas voltam como instâncias dela.
- **`table`** é o nome da tabela.
- **`boto g model`** escreve o repositório junto com o model e a migration; o
  `boto g repository` escreve só ele (veja
  [Gerando código]({{ '/guide/generators/' | relative_url }})).

## O que ele faz no boot

O plugin `:database` acha todos os repositórios do projeto, lê a tabela no
banco e para o boot quando eles não batem: uma coluna que a entidade tem e a
tabela não, um tipo que não cabe, um relacionamento sem repositório. O `id` e
os timestamps de um model vêm da tabela.

## Métodos prontos

```ruby
repo = Catalogo::ProductRepository
repo.find(1, includes: :category)          # model or nil (find! raises NotFound)
repo.all(order: :name, limit: 50, includes: [:category])
repo.where(price: 10..50, order: :price)   # equality, Range, Array (IN) and nil (IS NULL)
repo.find_by_name("Caneca")
repo.exists?(name: "Caneca")
repo.count
repo.create(name: "Caneca", price: BigDecimal("39.9"), category: categoria)
repo.update(1, price: BigDecimal("29.9"))
repo.delete(1)
repo.transaction { ... }
repo.test_transaction { ... }             # tests: always rolls back
```

| Método | Devolve |
|---|---|
| `find(id, includes: nil)` | a entidade ou `nil` |
| `find!(id, includes: nil)` | a entidade; levanta `Boto::Repository::NotFound` |
| `find_by(:field, value, includes: nil)`, `find_by_<field>(value)` | a primeira entidade com esse valor, ou `nil` |
| `all(order:, limit:, offset:, includes:)` | Array de entidades |
| `where(**filters, order:, limit:, offset:, includes:)` | Array de entidades |
| `count(**filters)`, `exists?(**filters)` | Integer, boolean |
| `create(**attributes)` | a entidade nova, com `id` e timestamps |
| `update(id, **attributes)` | a entidade depois da gravação, ou `nil` sem esse `id` |
| `delete(id)` | `true` quando uma linha foi apagada |
| `delete_where(**filters)` | linhas apagadas; recusa filtro vazio |
| `transaction(isolation:, savepoint:) { }` | o valor do bloco |
| `query` | um builder da tabela (veja [Consultas]({{ '/guide/queries/' | relative_url }})) |

- **Filtros e ordem são conferidos contra a entidade:** um nome que a entidade
  não declara levanta antes de qualquer SQL, então um valor vindo do request
  nunca escolhe uma coluna. `order`, `limit`, `offset` e `includes` são
  palavras da consulta; um campo com um desses nomes é filtrado com
  `find_by_<field>` ou `query`.
- **`includes:` sem N+1:** uma consulta por relacionamento, nunca uma por
  registro.
- **Validação antes do SQL:** `create` e `update` montam o model antes. O `id`
  (UUID v7, v4 ou autoincremento) e os timestamps são preenchidos pelo
  repositório; quem chama não consegue defini-los.
- **Erros do banco:** `Boto::Repository::UniqueViolation` e
  `Boto::Repository::ForeignKeyViolation`, sem os valores na mensagem.
- **Tabelas sem `id`:** `find`, `update` e `delete` levantam
  `Boto::Repository::MissingIdError` (veja [Banco de dados]({{ '/guide/database/' | relative_url }})).

## Escrita em lote

```ruby
items = Shop::ItemRepository
items.insert_many([{ order_id: 1, sku: "A", quantity: 2 }, { order_id: 1, sku: "B", quantity: 1 }, { order_id: 2, sku: "C", quantity: 5 }])  # => 3
items.update_many([{ id: 1, quantity: 3 }, { id: 2, sku: "B-2" }])  # => 2
items.delete_many([3, 3])                                           # => 1
```

De uma execução real no SQLite: o `insert_many` devolve a quantidade de linhas
gravadas, o `update_many` a quantidade de linhas que alterou e o `delete_many`
a quantidade apagada (um id repetido conta uma vez).

- **As mesmas conferências do `create`, `update` e `delete`:** uma chave
  desconhecida levanta, e `id`, `created_at` e `updated_at` são recusados como
  valor (no `update_many` o `id` só diz qual linha muda). As linhas de uma
  chamada têm o mesmo timestamp.
- **As linhas de uma chamada têm as mesmas chaves:** o `insert_many` levanta
  `ArgumentError` com o índice da primeira linha que difere.
- **Listas grandes são cortadas em lotes** pelo limite de binds do dialeto. Mais
  de um lote roda numa transação, ou na que já estiver aberta, então é tudo ou
  nada. Uma lista vazia dá `0` sem consulta.
- **Duplicata levanta:** o `insert_many` levanta `Boto::Repository::UniqueViolation`,
  ao contrário do `insert_all` do Rails, que pula a duplicata. Para gravar por
  cima de linhas existentes, use o `upsert_many`.

## Upserts

```ruby
products = Shop::ProductRepository

products.upsert({ sku: "A-1", name: "Caneca", price: BigDecimal("29.9") }, unique_by: :sku)  # => o produto
products.upsert_many([{ sku: "B-1", name: "Copo", price: BigDecimal("9") }, { sku: "C-1", name: "Prato", price: BigDecimal("12") }], unique_by: :sku)  # => 2
products.upsert_many([{ sku: "D-1", name: "Tigela", price: BigDecimal("5") }], unique_by: :sku, update: [:price])  # => 1
```

- **`unique_by:` é obrigatório** e nomeia a chave primária ou um índice único da
  tabela, como uma coluna ou um Array. Ele é conferido contra os índices da
  tabela antes de qualquer SQL. Uma chave sem índice levanta
  `Boto::Repository::UnknownUniqueIndex`, com as chaves que a tabela tem:

  ```text
  products: no primary key or unique index on (name); unique keys: (sku), (id)
  ```

- **`update:`** limita as colunas que mudam num conflito. Por padrão são todas as
  colunas enviadas, menos as de `unique_by:`. `update: []` levanta
  `ArgumentError`: sem coluna para atualizar o statement seria `DO NOTHING`, e um
  conflito não teria linha para devolver.
- **Chave repetida é recusada** antes de qualquer statement: duas linhas com o
  mesmo `unique_by:` levantam `ArgumentError`, igual no PostgreSQL e no SQLite.
- **O retorno:** o `upsert` devolve a entidade como o banco a gravou; o
  `upsert_many` devolve a quantidade de linhas gravadas.

## Atualizações e leituras

O `update` valida os campos que recebeu e grava só essas colunas, mais o
`updated_at`. As outras colunas ficam com o que o banco tem, então um trigger ou
um log de auditoria vê só as colunas que mudaram. Ele devolve a entidade como o
banco a gravou, e `nil` para um id que não existe.

Ler uma linha não confere de novo o que o banco já garante. As conferências que
sobram dependem do banco:

| Conferência | PostgreSQL | SQLite |
|---|---|---|
| campo obrigatório | pulada quando a coluna é `NOT NULL` | pulada quando a coluna é `NOT NULL` |
| tipo | pulada: o decoder da coluna dá a classe do campo | sempre conferido (um texto pode estar numa coluna `integer`) |
| `max:` de um `String` | pulada quando a coluna é `varchar(n)` e `n` cabe | sempre conferido |
| `precision:` e `scale:` de um `BigDecimal` | pulada quando a coluna é `numeric(p, s)` e os dois cabem | sempre conferidos |
| outras restrições | sempre conferidas | sempre conferidas |

## Depois do commit

```ruby
orders.transaction do
  orders.after_commit { log << :commit }
  orders.after_rollback { log << :rollback }
end
# log => [:commit]

orders.transaction do
  orders.after_commit { log << :commit }
  orders.after_rollback { log << :rollback }
  raise "boom"
end
# log => [:rollback]
```

De uma execução real no SQLite, com os ganchos registrados dentro do bloco. Fora
de uma transação, o `after_commit` roda na hora.

- **O `after_commit`** roda depois do `COMMIT` da transação de fora, na ordem em
  que foi registrado, com a conexão já liberada, então um `publish` funciona ali.
- **O `after_rollback`** roda depois do `ROLLBACK`. Fora de uma transação ele é
  ignorado, porque não há o que desfazer.
- **Um savepoint** (`savepoint: true`) desfeito roda os `after_rollback` dele e
  descarta os `after_commit` dele; a transação de fora segue.
- **Um erro num `after_commit`** não desfaz os dados, que já estão gravados. Os
  outros ganchos ainda rodam e o primeiro erro sobe a quem chamou o
  `transaction`. Um erro num `after_rollback` vai para o log, e sobe o erro que
  causou o rollback.

## Seus próprios métodos

Os métodos próprios de um repositório são métodos comuns, sem `self.`. Dentro
deles, `query`, `find`, `where`, `create`, `transaction` e os outros métodos do
repositório estão à mão; quem chama segue chamando pela classe
(`Tasks::CardRepository.search(board_id: 1, text: "bug")`).

```ruby
class Tasks::CardRepository < Boto::Repository
  entity Tasks::Card
  table :cards

  # ILIKE is case-insensitive on SQLite and Postgres. The builder escapes % and _ in the text, so they match themselves.
  def search(board_id:, text:, column_id: nil)
    scope = query.where(board_id:)
    scope = scope.where(column_id:) if column_id
    scope.where(query[:title].contains(text) | query[:description].contains(text)).order(:position, :id).all
  end
end
```
{: data-file="apps/tasks/src/repositories/card_repository.rb" }

Um método privado segue privado: não dá para chamá-lo pela classe. Um
método `def self.` continua funcionando, como um método de classe comum.

## `repository` e `repositories`

Operations, endpoints e middlewares declaram no topo da classe os
repositórios que usam e ganham um método privado com o nome curto, no lugar
de escrever a constante completa:

```ruby
class Scheduling::BookAppointment < Boto::Operation
  repositories :doctor_repository, :appointment_repository

  def call
    input => {doctor_id:, patient_name:, starts_at:, now:}
    doctor = doctor_repository.find(doctor_id)
    # ...
  end
end
```
{: data-file="apps/scheduling/src/operations/book_appointment.rb" }

```ruby
class Scheduling::V2::Doctors::Index < Boto::Endpoint
  repository :doctor_repository
  # ...
end
```

- **Um ou vários:** `repository :doctor_repository` declara um;
  `repositories :a, :b` declara vários numa linha. Um nome repetido para o
  boot.
- **Achado pelo nome:** o nome vira a constante sob o namespace do projeto
  (`:doctor_repository` -> `Scheduling::DoctorRepository`), com o nome do
  arquivo. `repository :archived_cards, Tasks::Archive::CardRepository` dá
  qualquer nome a um repositório do projeto, em qualquer pasta.
- **Conferido no boot:** uma constante que não existe, que não é um
  repositório ou que é de outro projeto levanta
  `Boto::Repository::UnknownRepository`; um nome que colide com um método da
  classe ou um `param` do endpoint levanta `Boto::Repository::NameConflict`.
  Sem app (um teste que chama a operation direto), a conferência roda no
  primeiro uso.
- **Nunca em views nem componentes:** a view não chega a um repositório.

## Transações

```ruby
OrderRepository.transaction { ... }
OrderRepository.transaction(isolation: :serializable) { ... }  # :read_committed, :repeatable_read, :serializable
OrderRepository.transaction(savepoint: true) { ... }           # nested, with SAVEPOINT
```

Só `isolation:` e `savepoint:`; outra chave levanta `ArgumentError`. As
chamadas a qualquer repositório do projeto dentro do bloco usam a mesma
conexão. `concurrently` e `publish` são recusados dentro de uma transação: o
primeiro usaria outras conexões, o segundo anunciaria uma mudança que ainda
pode ser desfeita.

## Testes

O `test_transaction` envolve um teste e desfaz o que ele gravou. Um `publish`
depois do commit de uma operation funciona dentro dele, como em produção; um
`publish` dentro de `transaction` e o `concurrently` seguem recusados. Ele não
pode rodar dentro de outra transação. O `after_commit` de uma `transaction` dentro
do teste roda quando essa transação interna commita, então o teste vê o efeito.
No `test/test_helper.rb`:

```ruby
module RollbackEachTest
  def run(...) = Pedidos::OrderRepository.test_transaction { super }
end
Minitest::Test.prepend(RollbackEachTest)
```
