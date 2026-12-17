---
title: Queries
parent: Guide
lang: en
permalink: /guide/queries/
nav_order: 9.5
---

# Queries

Inside a repository, `query` returns a builder of the repository's table
(`Boto::Orm::Query`). Each step returns a new builder and leaves the previous
one as it was, so a partial builder can be kept and reused without one filter
leaking into the other. Nothing reaches the database until a final method.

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

- **Columns are checked** against the entity, as in `where`: a name the entity
  does not have raises before any SQL.
- **Values always go as binds**, never inside the SQL.
- **`query` takes no block:** `query { |dataset| ... }` raises
  `ArgumentError` (see [Upgrading to 3.0]({{ '/guide/upgrading-to-3/' | relative_url }})).

## Steps

| Method | SQL |
|---|---|
| `where(field: value)` | `=`; an Array becomes `IN`, a Range `BETWEEN` or `>=`, `nil` `IS NULL` |
| `where(expression)` | an expression built with `query[:column]` |
| `query[:column] == / != / < / <= / > / >=` | comparison with a bind |
| `query[:column].in(list)`, `.null`, `.not_null` | `IN`, `IS NULL`, `IS NOT NULL` |
| `query[:column].like(pattern)`, `.ilike(pattern)` | the caller's pattern (escape with `\`) |
| `query[:column].contains(text)`, `.starts_with(text)` | case-insensitive match, with `%` and `_` escaped by Boto |
| <code>a &#124; b</code>, `a & b`, `!a` | `OR`, `AND`, `NOT` |
| `order(:a, query[:b].desc)`, `limit(n)`, `offset(n)` | `ORDER BY`, `LIMIT`, `OFFSET` |
| `query.sql("lower(title) = ?", value)` | a raw fragment, with `?` binds only |
| `distinct` | `SELECT DISTINCT`, for `all`, `values` and `count` |
| `includes(*names)` | the relationships `all(includes:)` loads, one query each |
| `group(*names)`, `having(expression)` | `GROUP BY` and `HAVING` (see [Groups](#groups)) |
| `joins`, `left_joins`, `right_joins`, `full_joins`, `cross_joins` | `INNER`, `LEFT OUTER`, `RIGHT OUTER`, `FULL OUTER` and `CROSS JOIN` (see [Joins](#joins)) |

Two `where` calls join with `AND`. The SQL of a builder of `pool.query(:cards)`,
from a real run on SQLite (in a repository, the `SELECT` lists the entity's
columns instead of `*`):

```ruby
cards = pool.query(:cards).where(board_id: 1)
cards.where(cards[:due_at] < "2026-12-14").where(done: false).order(cards[:due_at].desc).to_sql
# => ["SELECT * FROM \"cards\" WHERE \"board_id\" = ? AND \"due_at\" < ? AND \"done\" = ? ORDER BY \"due_at\" DESC",
#     [1, "2026-12-14", false]]
```

## Finals

The only methods that reach the database.

| Method | Returns |
|---|---|
| `all(includes: nil)` | Array of entities |
| `first(includes: nil)` | the first entity or `nil` (adds `LIMIT 1`) |
| `count` | Integer (`SELECT COUNT(*)`, ignores `order` and `limit`) |
| `exists?` | boolean |
| `delete` | rows deleted; refuses a builder without `where` |
| `update(field: value)` | rows changed; refuses a builder without `where` |
| `to_sql` | `[sql, binds]`, without running (tests and debugging) |
| `values(*names)` | an Array of the values of one name, or an Array of rows with several names (see [Reading columns](#reading-columns)) |
| `sum(name)`, `average(name)`, `minimum(name)`, `maximum(name)`, `count(name)` | the aggregate of a column (see [Aggregates](#aggregates)) |
| `last(includes: nil)` | the last entity, or `nil` (see [Reading columns](#reading-columns)) |

`includes:` loads relationships as in `find` and `where`, one query per
relationship.

## Reading columns

`values` builds no entity, so it is the way to read many rows. Each column comes
out with the type of the entity's field. `last` inverts each `order` (`asc`
becomes `desc`) and, without `order`, uses `id desc`. With `limit` or `offset`
it raises `ArgumentError`, because inverting the order would change which rows
are picked.

```ruby
class Shop::OrderRepository < Boto::Repository
  entity Shop::Order
  table :orders

  def paid_ids = query.where(status: "paid").order(:id).values(:id)
  def paid_totals = query.where(status: "paid").order(:id).values(:id, :total)
  def statuses = query.distinct.order(:status).values(:status)
  def latest = query.order(:id).last
end
```
{: data-file="apps/shop/src/repositories/order_repository.rb" }

From a run on SQLite, with four orders, two of them paid:

```ruby
paid_ids     # => [2, 3]
paid_totals  # => [[2, 0.12e4], [3, 0.4e3]]
statuses     # => ["new", "paid"]
latest.id    # => 4
```

## Aggregates

Aggregates run under `where` and `distinct`; `order`, `limit` and `offset` do
not change them, as in SQL. A set with no rows gives `0` for `sum` and `nil` for
the others.

```ruby
class Shop::OrderRepository < Boto::Repository
  entity Shop::Order
  table :orders

  def revenue = query.where(status: "paid").sum(:total)
  def average_order = query.average(:total)
  def cheapest = query.minimum(:total)
  def biggest = query.maximum(:total)
  def priced = query.count(:total)
end
```
{: data-file="apps/shop/src/repositories/order_repository.rb" }

From the same run: `revenue` is `0.16e4`, `average_order` is `0.41e3`,
`cheapest` is `0.1e2`, `biggest` is `0.12e4` and `priced` is `4`.

- `sum`, `minimum` and `maximum` come out with the type of the column
  (`BigDecimal`, `Time`...).
- `count(name)` counts the rows whose column is not `NULL`; `count` alone counts
  the rows.
- `sum` and `average` need a numeric column: any other raises `ArgumentError`.

## Groups

`group` turns the aggregates and `count` into a Hash: the key is the value of
the column, decoded, and the value is the aggregate. With two or more names, the
key is an Array.

```ruby
class Shop::OrderRepository < Boto::Repository
  entity Shop::Order
  table :orders

  def per_status = query.group(:status).count
  def big_customers = query.group(:customer_id).having(query[:total].sum > 1000).sum(:total)
  def priced_per_status = query.group(:status).count(:total)
end
```
{: data-file="apps/shop/src/repositories/order_repository.rb" }

```ruby
per_status        # => {"new" => 2, "paid" => 2}
big_customers     # => {7 => 0.16e4}
priced_per_status # => {"new" => 2, "paid" => 2}
```

- `having` takes conditions on the aggregates of a column: `query[:total].sum`,
  `.average`, `.minimum`, `.maximum` and `.count`, with the same operators as a
  column. Without `group`, `having` raises `ArgumentError`.
- `order` takes an aggregate too: `order(query[:total].sum.desc)`.
- `count(name)` skips the `NULL` values inside each group.
- A grouped query gives no entities: `all` raises `ArgumentError`, because a
  grouped row is not an entity.

## Joins

A join brings the rows of another table into the query: `joins` is an
`INNER JOIN`, `left_joins` a `LEFT OUTER JOIN`, `right_joins` a `RIGHT OUTER
JOIN`, `full_joins` a `FULL OUTER JOIN` and `cross_joins` a `CROSS JOIN`. A
relation name joins by the key the model declares; a repository (or a table, in
the pool) takes an `on:` condition.

```ruby
class Shop::OrderRepository < Boto::Repository
  entity Shop::Order
  table :orders

  # The key comes from the relation the model declares (belongs_to or has_many).
  def from_city(city) = query.joins(:customer).where(query[:customer, :city] == city).order(:id).all
  def without_items = query.left_joins(:items).where(query[:items, :id].null).order(:id).all
  def item_count = query.left_joins(:items).group(:id).count([:items, :id])

  # The general form: a repository (or a table, in the pool), with on: and as:.
  def replacements
    query.joins(Shop::OrderRepository, as: :original, on: query[:replaces_id] == query[:original, :id])
         .values(:id, [:original, :id])
  end

  def buyer_emails = query.left_joins(:customer).order(:id).values(:id, [:customer, :email])
end
```
{: data-file="apps/shop/src/repositories/order_repository.rb" }

From a run on SQLite, with four orders: order 2 replaces order 1, orders 3 and 4
have no items, and order 4 points to a customer that has no row:

```ruby
from_city("Recife") # => [1, 3]
without_items       # => [3, 4]
item_count          # => {1 => 2, 2 => 1, 3 => 0, 4 => 0}
replacements        # => [[2, 1]]
buyer_emails        # => [[1, "ana@x.com"], [2, "bruno@x.com"], [3, "ana@x.com"], [4, nil]]
```

The same joins on the pool, with a table name and an `on:`:

```ruby
pool = Boto::Database::Connections.for(Shop)
orders = pool.query(:orders)
orders.left_joins(:customers, on: orders[:customer_id] == orders[:customers, :id])
      .values(:id, [:customers, :email])
orders.cross_joins(:items).count # => 12
```

The SQL of `from_city` with `to_sql` in place of `all`, from the same run: with a
join, every column comes out qualified.

```ruby
["SELECT \"orders\".\"id\", \"orders\".\"total\", \"orders\".\"replaces_id\", \"orders\".\"customer_id\" FROM \"orders\" INNER JOIN \"customers\" AS \"customer\" ON \"orders\".\"customer_id\" = \"customer\".\"id\" WHERE \"customer\".\"city\" = ?", ["Recife"]]
```

- **Two forms.** By relation, `joins(:customer)` (one or more names): the `ON`
  comes from the key of the `belongs_to` or `has_many`, and the alias is the
  relation's name. General, `joins(target, as:, on:)`: `target` is a Repository
  (in a repository) or a table Symbol (in the pool). The default alias is the
  table's name; `as:` is required when the table is already in the query (a
  self join, or the same table twice). An unknown relation raises
  `ArgumentError`, as `includes` does, and so does a repeated alias.
- **`on:`** is a condition of the builder (`==`, `<`, `&`, `|`, `null`...) with
  columns from both sides; values go as binds. The pool needs `on:` for a
  table, and `cross_joins` refuses it. A column of an alias that is not in the
  query yet raises `ArgumentError`.
- **Bound column:** `query[:alias, :member]` is the form in conditions (`where`,
  `on:`, `having`). In `values`, `group` and the aggregates (`count` too), a
  name goes as `[:alias, :member]`; a `query[...]` there raises `ArgumentError`.
- **Qualified columns:** with any join, every column comes out qualified
  (`"orders"."id"`, `"original"."id"`), so equal names do not clash.
- **What a repository returns:** `all`, `first` and `last` read only the columns
  of the main entity; the relation is not loaded (use `includes` for that). With
  `joins`, `left_joins` and `cross_joins` they always give an entity. With
  `right_joins` and `full_joins` the main row can be missing, so `all`, `first`
  and `last` raise `ArgumentError`; `values`, `count`, the aggregates and
  `exists?` still work.
- **Repeated rows:** `has_many` and `cross_joins` repeat the main row. Combine
  with `distinct`; Boto does not add a `DISTINCT` by itself.
- **Order:** the joins go into the SQL in the order of the steps, and an `on:`
  can use the aliases of the joins before it.
- **Database:** PostgreSQL has all five. SQLite has `RIGHT` and `FULL` from
  version 3.39; below it, `right_joins` and `full_joins` raise
  `Boto::Orm::Unsupported` with the version found, before any SQL.

`delete` and `update` refuse a builder with a join: the statement would not say
which joined table it touches.
{: .note }

## Conditional and relative updates

`update` writes a single `UPDATE ... SET ... WHERE ...`, with the values as
binds. It is the way to write an update that only one of two concurrent
requests wins, and an atomic increment (`+` and `-` take numbers only):

```ruby
class Tickets::RefreshTokenRepository < Boto::Repository
  entity Tickets::RefreshToken
  table :refresh_tokens

  # One conditional update: of two rotations racing for the same token, only one changes a row (returns 1, then 0).
  def consume(id, at) = query.where(id:, used_at: nil).update(used_at: at)
end
```
{: data-file="apps/tickets/src/repositories/refresh_token_repository.rb" }

```ruby
versions = query.where(name:)
versions.update(version: versions[:version] + 1)
```
{: data-file="apps/tickets/src/repositories/channel_version_repository.rb" }

The columns go through the same check as `update` by id (members of the entity,
without `id` and `created_at`), and `updated_at` is filled in when the entity has it.

## Outside a repository

`pool.query(:table)` returns the same builder for code without a repository (the
management UI does this); there the finals return hashes instead of entities. A
project reaches its pool with `Boto::Database::Connections.for(Namespace)`.
