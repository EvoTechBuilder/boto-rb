---
title: Repositories
parent: Guide
lang: en
permalink: /guide/repositories/
nav_order: 9.2
---

# Repositories

A repository is the only door between a project and its database. Each one is a
subclass of `Boto::Repository` in `src/repositories/`, tied to one entity and one
table; endpoints and operations never write SQL, they call the repository. It
comes with the gem `boto-rb-data` and runs on the database layer
[`Boto::Orm`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-data/lib/boto/orm), which lives in the same gem.

```ruby
class Catalogo::ProductRepository < Boto::Repository
  entity Catalogo::Product
  table :products
end
```

- **`entity`** is a [`Boto::Model`]({{ '/guide/database/' | relative_url }}#models)
  or a `Data` class. Rows come back as instances of it.
- **`table`** is the table's name.
- **`boto g model`** writes the repository together with the model and the
  migration; `boto g repository` writes it alone (see
  [Generating code]({{ '/guide/generators/' | relative_url }})).

## What it does at boot

The `:database` plugin finds every repository of the project, reads the table
from the database and stops the boot when they do not match: a column the entity
has and the table does not, a type that does not fit, a relationship without a
repository. A model's `id` and timestamps come from the table.

## Built-in methods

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

| Method | Returns |
|---|---|
| `find(id, includes: nil)` | the entity or `nil` |
| `find!(id, includes: nil)` | the entity; raises `Boto::Repository::NotFound` |
| `find_by(:field, value, includes: nil)`, `find_by_<field>(value)` | the first entity with that value, or `nil` |
| `all(order:, limit:, offset:, includes:)` | Array of entities |
| `where(**filters, order:, limit:, offset:, includes:)` | Array of entities |
| `count(**filters)`, `exists?(**filters)` | Integer, boolean |
| `create(**attributes)` | the new entity, with `id` and timestamps |
| `update(id, **attributes)` | the entity after the write, or `nil` without that `id` |
| `delete(id)` | `true` when a row was deleted |
| `delete_where(**filters)` | rows deleted; refuses an empty filter |
| `transaction(isolation:, savepoint:) { }` | the block's value |
| `query` | a builder of the table (see [Queries]({{ '/guide/queries/' | relative_url }})) |

- **Filters and order are checked against the entity:** a name the entity does not
  declare raises before any SQL, so a value from a request never picks a column.
  `order`, `limit`, `offset` and `includes` are keywords of the query; a field with
  one of those names is filtered with `find_by_<field>` or `query`.
- **`includes:` without N+1:** one query per relationship, never one per record.
- **Validation before the SQL:** `create` and `update` build the model first. The
  `id` (UUID v7, v4 or autoincrement) and the timestamps are filled in by the
  repository; a caller cannot set them.
- **Database errors:** `Boto::Repository::UniqueViolation` and
  `Boto::Repository::ForeignKeyViolation`, without the values in the message.
- **Tables without `id`:** `find`, `update` and `delete` raise
  `Boto::Repository::MissingIdError` (see [Database]({{ '/guide/database/' | relative_url }})).

## Batch writes

```ruby
items = Shop::ItemRepository
items.insert_many([{ order_id: 1, sku: "A", quantity: 2 }, { order_id: 1, sku: "B", quantity: 1 }, { order_id: 2, sku: "C", quantity: 5 }])  # => 3
items.update_many([{ id: 1, quantity: 3 }, { id: 2, sku: "B-2" }])  # => 2
items.delete_many([3, 3])                                           # => 1
```

From a run on SQLite: `insert_many` gives the number of rows written,
`update_many` the number of rows it changed and `delete_many` the number of rows
deleted (a repeated id counts once).

- **The same checks as `create`, `update` and `delete`:** an unknown key raises,
  and `id`, `created_at` and `updated_at` are refused as values (in `update_many`
  the `id` only says which row changes). The rows of one call share the same
  timestamp.
- **Rows of one call have the same keys:** `insert_many` raises `ArgumentError`
  with the index of the first row that differs.
- **Big lists are cut in batches** by the dialect's bind limit. More than one
  batch runs in one transaction, or in the one already open, so it is all or
  nothing. An empty list gives `0` without a query.
- **A duplicate raises:** `insert_many` raises `Boto::Repository::UniqueViolation`,
  unlike Rails' `insert_all`, which skips the duplicate. To write over existing
  rows, use `upsert_many`.

## Upserts

```ruby
products = Shop::ProductRepository

products.upsert({ sku: "A-1", name: "Caneca", price: BigDecimal("29.9") }, unique_by: :sku)  # => the product
products.upsert_many([{ sku: "B-1", name: "Copo", price: BigDecimal("9") }, { sku: "C-1", name: "Prato", price: BigDecimal("12") }], unique_by: :sku)  # => 2
products.upsert_many([{ sku: "D-1", name: "Tigela", price: BigDecimal("5") }], unique_by: :sku, update: [:price])  # => 1
```

- **`unique_by:` is required** and names the primary key or a unique index of the
  table, as one column or an Array. It is checked against the indexes of the
  table before any SQL. A key that has no index raises
  `Boto::Repository::UnknownUniqueIndex`, with the keys the table does have:

  ```text
  products: no primary key or unique index on (name); unique keys: (sku), (id)
  ```

- **`update:`** limits the columns that change on a conflict. By default these
  are all the sent columns, except the ones in `unique_by:`. `update: []` raises
  `ArgumentError`: without a column to update the statement would be `DO NOTHING`,
  and a conflict would have no row to return.
- **A repeated key is refused** before any statement runs: two rows with the same
  `unique_by:` raise `ArgumentError`, the same on PostgreSQL and SQLite.
- **The return:** `upsert` gives the entity as the database wrote it; `upsert_many`
  gives the number of rows written.

## Updates and reads

`update` validates the fields it was given and writes only those columns, plus
`updated_at`. The other columns keep what the database has, so a trigger or an
audit log sees only the columns that changed. It returns the entity as the
database wrote it, and `nil` for an id that does not exist.

Reading a row does not check again what the database already guarantees. The
checks left depend on the database:

| Check | PostgreSQL | SQLite |
|---|---|---|
| required field | skipped when the column is `NOT NULL` | skipped when the column is `NOT NULL` |
| type | skipped: the column's decoder gives the field's class | always checked (a text can sit in an `integer` column) |
| `max:` of a `String` | skipped when the column is `varchar(n)` and `n` fits | always checked |
| `precision:` and `scale:` of a `BigDecimal` | skipped when the column is `numeric(p, s)` and both fit | always checked |
| other constraints | always checked | always checked |

## After the commit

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

From a run on SQLite, with the hooks registered inside the block. Outside a
transaction, `after_commit` runs at once.

- **`after_commit`** runs after the `COMMIT` of the outer transaction, in the order
  it was registered, with the connection already released, so a `publish` works
  there.
- **`after_rollback`** runs after the `ROLLBACK`. Outside a transaction it is
  ignored, because there is nothing to undo.
- **A savepoint** (`savepoint: true`) that is rolled back runs its `after_rollback`
  hooks and drops its `after_commit` hooks; the outer transaction goes on.
- **An error in an `after_commit`** does not undo the data, which is already
  committed. The other hooks still run and the first error goes to the caller of
  `transaction`. An error in an `after_rollback` goes to the log, and the error
  that caused the rollback is the one raised.

## Your own methods

A repository's own methods are plain methods, without `self.`. Inside them,
`query`, `find`, `where`, `create`, `transaction` and the other methods of
the repository are at hand; callers still call them on the class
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

A private method stays private: it is not reachable from the class. A
`def self.` method still works, as a plain class method.

## `repository` and `repositories`

Operations, endpoints and middlewares declare the repositories they use at the
top of the class and get a private method with the short name, instead of
writing the full constant:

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

- **One or several:** `repository :doctor_repository` declares one;
  `repositories :a, :b` declares several in one line. A repeated name stops
  the boot.
- **Found by name:** the name becomes the constant under the project's
  namespace (`:doctor_repository` -> `Scheduling::DoctorRepository`), with the
  name of the file. `repository :archived_cards, Tasks::Archive::CardRepository`
  gives any name to a repository of the project, in any folder.
- **Checked at boot:** a constant that does not exist, is not a repository or
  belongs to another project raises `Boto::Repository::UnknownRepository`; a
  name that clashes with a method of the class or a `param` of the endpoint
  raises `Boto::Repository::NameConflict`. Without an app (a test calling the
  operation directly), the check runs on first use.
- **Not in views or components:** the view never reaches a repository.

## Transactions

```ruby
OrderRepository.transaction { ... }
OrderRepository.transaction(isolation: :serializable) { ... }  # :read_committed, :repeatable_read, :serializable
OrderRepository.transaction(savepoint: true) { ... }           # nested, with SAVEPOINT
```

Only `isolation:` and `savepoint:`; any other key raises `ArgumentError`. The
calls to any repository of the project inside the block share its connection.
`concurrently` and `publish` are refused inside a transaction: the first would use
other connections, the second would announce a change that may still roll back.

## Tests

`test_transaction` wraps a test and rolls back what it wrote. A `publish` after an
operation's commit works inside it, as it does in production; a `publish` inside a
`transaction` and `concurrently` are still refused. It cannot run inside another
transaction. The `after_commit` of a `transaction` inside the test runs when that
inner transaction commits, so the test sees its effect. In `test/test_helper.rb`:

```ruby
module RollbackEachTest
  def run(...) = Pedidos::OrderRepository.test_transaction { super }
end
Minitest::Test.prepend(RollbackEachTest)
```
