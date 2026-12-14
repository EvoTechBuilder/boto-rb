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

`includes:` loads relationships as in `find` and `where`, one query per
relationship.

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
