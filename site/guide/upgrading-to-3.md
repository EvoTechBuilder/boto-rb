---
title: Upgrading to 3.0
parent: Guide
lang: en
permalink: /guide/upgrading-to-3/
nav_order: 23
---

# Upgrading to 3.0

Boto 3.0 replaces Sequel with its own database layer, [`Boto::Orm`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-data/lib/boto/orm), which
lives in the `boto-rb-data` gem (proposal 0071). Models, repositories, `database.yml` and the Botofile stay the
same; what changes is the code that reached Sequel directly.

Before upgrading, run `boto check` on the 2.x solution: it warns about every line
of a project that names `Sequel` (in `src/` and `db/migrations/`) and about a MySQL
URL or adapter in `config/database.yml`.
{: .note }

## `query` takes no block

`query { |dataset| ... }` raises `ArgumentError`. `query` now returns a builder
that ends in `all`, `first`, `count`, `exists?`, `delete` or `update` (see
[Queries]({{ '/guide/queries/' | relative_url }})). Before, on Sequel:

```ruby
def self.search(board_id:, text:, column_id: nil)
  pattern = "%#{text.gsub(/[\\%_]/) { "\\#{_1}" }}%"
  query do |dataset|
    scope = dataset.where(board_id:)
    scope = scope.where(column_id:) if column_id
    scope.where(Sequel.ilike(:title, pattern) | Sequel.ilike(:description, pattern)).order(:position, :id)
  end
end
```

After:

```ruby
def search(board_id:, text:, column_id: nil)
  scope = query.where(board_id:)
  scope = scope.where(column_id:) if column_id
  scope.where(query[:title].contains(text) | query[:description].contains(text)).order(:position, :id).all
end
```

| Sequel | `Boto::Orm` (in `boto-rb-data`) |
|---|---|
| `Sequel.ilike(:title, pattern)` | `query[:title].ilike(pattern)`, or `.contains(text)` without escaping by hand |
| `Sequel.desc(:due_at)` | `query[:due_at].desc` |
| `Sequel[:due_at] < now` | `query[:due_at] < now` |
| `Sequel.lit("lower(title) = ?", value)` | `query.sql("lower(title) = ?", value)` |
| `dataset.where(...).update(...)` | `query.where(...).update(...)`; refuses without `where` |
| `Sequel[:version] + 1` in an update | `versions[:version] + 1` |

The private helper `where_dataset` is gone too: `query.where(...)` replaces it.

## Sequel and ActiveRecord names

| Sequel or ActiveRecord | `Boto::Orm` (in `boto-rb-data`) |
|---|---|
| `pluck(:id)` (ActiveRecord), `select_map(:id)` (Sequel) | `query.values(:id)`; with several names, one Array per row |
| `insert_all(rows)` (ActiveRecord), `multi_insert(rows)` (Sequel) | `insert_many(rows)`; a duplicate raises `Boto::Repository::UniqueViolation`, with no `DO NOTHING` |
| `upsert_all(rows, unique_by:)` (ActiveRecord) | `upsert_many(rows, unique_by:)`, with `update:` to limit the columns |
| `Model.where(...).update_all(...)` (ActiveRecord) | `query.where(...).update(...)`; refuses a builder without `where` |
| `sum`, `average`, `minimum`, `maximum` | the same names on the builder: `query.where(...).sum(:total)` |
| `group(...)`, `having(...)` | the same names; `having` takes `query[:total].sum > 1000` |
| `joins(:customer)`, `left_outer_joins(:items)` (ActiveRecord); `join(:customers, id: :customer_id)`, `left_join(...)` (Sequel) | `joins` and `left_joins`, by relation name or with `on:`; `right_joins`, `full_joins` and `cross_joins` too (see [Joins]({{ '/guide/queries/#joins' | relative_url }})) |
| `last` | `query.order(:id).last` |
| `after_commit`, `after_rollback` | the same names on the repository and on the pool |

## Methods without `self.`

A repository's own methods can be written without `self.` (`def search`); callers
still call them on the class. `def self.` keeps working, so this change is
optional. `boto g repository`, the site and the examples use the new form.

## Transactions

`transaction` takes only `isolation:` (`:read_committed`, `:repeatable_read`,
`:serializable`) and `savepoint:`. Any other key, such as Sequel's
`rollback:` or `retry_on:`, raises `ArgumentError`.

## Migrations

Every file in `db/migrations/` must return `Boto::Migration.define { }`, and a
file with `Sequel.migration` stops `boto db migrate`. Rewrite it with the same
`create_table`, `alter_table` and `drop_table`, or put the SQL in `execute`
inside `up` and `down`.

## MySQL

Boto 3.0 supports SQLite and PostgreSQL. A `mysql://`, `mysql2://` or `trilogy://`
URL, or `adapter: mysql`, `mysql2` or `trilogy`, stops the boot with
`MySQL is not supported since Boto 3.0: use SQLite or PostgreSQL`.

## The `:database` logger option

`plugin.use :database, logger:` stops the boot. The SQL of each request shows in
the [telemetry]({{ '/guide/telemetry/' | relative_url }}) traces; for anything
else, `pool.instrument { |sql, seconds| ... }`.

## Code that held a `Sequel::Database`

`Boto::Database::Connections.for(Namespace)` returns a `Boto::Orm::Pool`:
`pool.query(:table)` (finals return hashes), `pool.select(sql, binds)`,
`pool.execute(sql, binds)`, `pool.transaction { }` and `pool.schema.columns(:table)`.
Remove `sequel` from the project's `Gemfile` once nothing names it, and run
`boto bundle`.

## A model that redefines `initialize`

**BREAKING.** A model that defines its own `initialize` raises
`Boto::Model::Invalid` when it is compiled, at boot. Repositories read rows with
`Boto::Model.restore`, which skips that code, so the checks move to the model
DSL: the options of `field`, such as `max:`, `precision:`, `scale:` and
`required: false`, and `belongs_to` and `has_many`.

```ruby
class Bad::Order < Boto::Model
  field :total, BigDecimal, precision: 10, scale: 2

  def initialize(**attrs)
    super
  end
end
# Bad::Order.compile! raises Boto::Model::Invalid:
#   initialize is redefined: restore skips its code, so validate through the model DSL (field, belongs_to, has_many)
```

## New in 3.0, optional

Operations, endpoints and middlewares can declare `repository :name` or
`repositories :a, :b` and call the repository by its short name (see
[Repositories]({{ '/guide/repositories/' | relative_url }})). The full name keeps working.

## Migrating from `Boto::PageEndpoint`

`Boto::PageEndpoint`, the page class of the web template before 2.0, is gone. A page that used it becomes an endpoint and a view:

1. **Keep the route in the endpoint.** Rewrite the file in `endpoints/` as a `Boto::Endpoint`, with its `get`, its `param` and a `returns` schema, and move the data loading of `mount` into its `call`.
2. **Create the view in `views/`,** with the same path: `endpoints/orders/index.rb` mirrors `views/orders/index.rb`. Move the states, the `layout`, the `title` and the actions to it, and write `mount(value)` with the return of the endpoint. The template stays where it is, in `views/`.
3. **Replace the operations and repositories in the actions** with `call_endpoint`. Each write gets an endpoint with its verb and its schema, which carries the `:auth`, the `authorize` and the `rate_limit` of the project.
4. **Move the request reads to the endpoint:** the cookies that the page read through `request` become `cookie :name` and `get_cookie` in the endpoint; `principal` and the `authorize` are the endpoint's. The view keeps the cookies it writes in its actions (`set_cookie`).
5. **Keep the `subscribe`.** The view and the component keep the channel. The event runs the endpoint again, not the `mount` with the business code.
6. **Run `boto check`.** The `view_layer` check must pass, and each warning points to a file. Then run the tests: the endpoint is tested with `call`, and the view with `build`.
