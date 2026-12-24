---
title: Database
parent: Guide
lang: en
permalink: /guide/database/
nav_order: 9
---

# Database

The gem [`boto-rb-data`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-data), which `boto new` already puts in the
Gemfile, brings typed models, repositories, relationships and migrations, on top of
Boto's own database layer, [`Boto::Orm`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-data/lib/boto/orm), which lives in the same gem
(connection pool, SQLite and PostgreSQL drivers, query builder). Boto supports SQLite and PostgreSQL.

## Configuration

```bash
boto new loja                      # SQLite by default; --database postgres
boto add webapi catalogo           # generates apps/catalogo/config/database.yml
```

```yaml
development:
  url: "<%= env.fetch("DATABASE_URL", "sqlite://db/development.sqlite3") %>"
  pool: 5
test:
  url: "<%= env.fetch("DATABASE_URL", "sqlite://db/test.sqlite3") %>"
production:
  url: "<%= env.fetch("DATABASE_URL") %>"
  pool: <%= env.fetch("DB_POOL", "10") %>
```
{: data-file="apps/catalogo/config/database.yml" }

- **The `:database` plugin turns on by itself** when the project has
  `config/database.yml`: it connects at boot, checks the tables and joins the
  `/health/ready`. There is no `plugin.use :database` in `config/plugins.rb`.
- **The ERB reads the project's `env`** (`.env` and the process) **and `credentials`**
  (`credentials.fetch(:database, :password)`, see [Credentials]({{ '/guide/credentials/' | relative_url }})). Passwords stay
  out of the file, and only the environment being read needs its variables and credentials.
- **SQLite is relative to the project folder:** `sqlite://db/development.sqlite3` lives
  in `apps/catalogo/db/`. Put the URL in quotes in the YAML.

The connection lives only in this file. Besides `url`, each environment accepts
separate fields, alone or together with the `url` (the fields win over the URL),
and the PostgreSQL options:

```yaml
production:
  url: "<%= env.fetch("DATABASE_URL") %>"
  password: "<%= env.fetch("DATABASE_PASSWORD") %>"
  pool: 10
  pool_timeout: 5
  sslmode: verify-full
  sslrootcert: /etc/ssl/rds.pem
  connect_timeout: 5
  search_path: [catalogo, public]
  application_name: catalogo
  driver_options:
    keepalives_idle: 30
```
{: data-file="apps/catalogo/config/database.yml" }

| Key | Description |
|---|---|
| `url` | Connection URL. Optional when `adapter` is present. |
| `adapter`, `host`, `port`, `database`, `username`, `password` | Separate fields; `adapter` is required without `url`. |
| `pool` | Connections in the pool (default `5`). |
| `pool_timeout` | Seconds to wait for a free connection. |
| `prepared_statements` | `true` (default) or `false`. On PostgreSQL, a SQL that runs a second time on a connection is prepared. |
| `sslmode`, `sslrootcert`, `connect_timeout`, `search_path`, `encoding`, `application_name` | PostgreSQL options. |
| `driver_options` | Hash passed as is to the driver, for the other libpq options. |

An unknown key stops the boot (`user` is called `username`), and so does a MySQL
URL or adapter (`mysql://`, `mysql2://`, `trilogy://`). The messages
name the keys, never the values.

### Prepared statements

On PostgreSQL, each connection prepares the SQL it runs for the second time
and keeps up to 256 of them, so the server stops planning the same query on
every call (a `find` takes about 15% less). Nothing changes in the code:
the SQL, the binds and the instrumentation are the same.

- **PgBouncer in transaction mode** before 1.21 does not keep prepared
  statements across transactions: turn them off with
  `prepared_statements: false`. From 1.21 on, set `max_prepared_statements`
  in PgBouncer.
- **Very uneven data:** after a few runs PostgreSQL may switch to a generic
  plan, the same for every value. If a query gets slower because of it, set
  `plan_cache_mode = force_custom_plan` in the database or turn the option
  off for the project.
- **A migration that changes a table** in the same process: the prepared
  statement is dropped and the query runs again; inside a transaction it
  raises, and the next call prepares it again.

## Models

```ruby
class Catalogo::Category < Boto::Model
  field :name, String, min: 1, max: 80
  has_many :products
end
```
{: data-file="apps/catalogo/src/models/category.rb" }

```ruby
class Catalogo::Product < Boto::Model
  field :name,  String, max: 120
  field :price, BigDecimal, min: 0, precision: 10, scale: 2
  field :description, String, required: false, text: true
  belongs_to :category
end
```
{: data-file="apps/catalogo/src/models/product.rb" }

- **Typed and strict:** the same `field` as the schemas (`String`, `Integer`,
  `Float`, `BigDecimal`, `Boto::Boolean`, `Date`, `Time`, `Boto::LocalTime`, `Boto::Uuid`,
  `Boto::Json`, with `required:`, `min:`, `max:`, `pattern:`, `enum:`, `precision:` and
  `scale:`). The `new` and the `with` validate everything, without converting, and raise `Boto::Model::Invalid` with
  all the errors.
- **Immutable and by value**, like a `Data`: `with`, `==`, `to_h` and pattern
  matching.
- **`Boto::Attachment` is a field type too.** `field :image, Boto::Attachment, required: false`
  keeps a stored file (the service, the key, the name, the type, the size and the checksum
  that `storage.put` returns). The column is `json` (`t.json :image`), and the repository
  reads it back as a `Boto::Attachment`. `boto g model catalogo product image:attachment`
  writes both; see [File uploads]({{ '/guide/uploads/' | relative_url }}).
- **`id`, `created_at` and `updated_at` are implicit.** The type of `id` comes from the
  `ids` of the Botofile (`:integer`, `:uuid_v7` or `:uuid_v4`). `timestamps false`
  turns the timestamps off.
- **Relationships by name:** `belongs_to :category` creates `category_id`, and
  `has_many :products` finds `Catalogo::Product` by convention (`model:` and
  `key:` override it). Reading a relationship that is not loaded raises
  `Boto::Model::NotLoadedError`.

## Repositories

```ruby
class Catalogo::ProductRepository < Boto::Repository
  entity Catalogo::Product
  table :products
end
```

```ruby
Catalogo::ProductRepository.find(1, includes: :category)
Catalogo::ProductRepository.where(price: 10..50, order: :price)
Catalogo::ProductRepository.create(name: "Caneca", price: BigDecimal("39.9"), category: categoria)
```

Each repository ties one entity to one table, and it is the only place that
reaches the database. Its methods, your own methods, `repository` and
`repositories` in operations, transactions and tests are in
[Repositories]({{ '/guide/repositories/' | relative_url }}); the query builder
is in [Queries]({{ '/guide/queries/' | relative_url }}).

## Tables without `id`

```ruby
class Catalogo::ProductTag < Boto::Model
  belongs_to :product
  belongs_to :tag
end
```

The model finds the format from the table: without `id` in the table, it has no `id`;
without `created_at` and `updated_at`, it has no timestamps. `id false` and
`timestamps false` are only needed in a model without a database (for example, in a
`library` project), or to make the decision explicit. If the declaration
contradicts the table, the boot fails.

```ruby
Boto::Migration.define do
  create_table :product_tags, id: false, timestamps: false do |t|
    t.references :product
    t.references :tag
    t.primary_key [:product_id, :tag_id]
  end
end
```

- `boto g model catalogo product_tag product:references tag:references --no-id --no-timestamps`
  generates the migration with both; the model is generated without the declarations.
- The repository accepts `where`, `all`, `create`, `exists?`, `count`,
  `includes:` and `delete_where(**filters)`; `find`, `update` and `delete` raise
  `Boto::Repository::MissingIdError`.

## Migrations

```ruby
Boto::Migration.define do
  create_table :products do |t|              # id and timestamps from the project's ids
    t.string :name, null: false, size: 120
    t.decimal :price, null: false, precision: 10, scale: 2
    t.text :description
    t.references :category                   # category_id with the PK type, and the FK
  end
end
```
{: data-file="apps/catalogo/db/migrations/20261128140000_create_products.rb" }

- **Boto types** (`string`, `text`, `integer`, `bigint`, `float`, `decimal`,
  `boolean`, `date`, `time`, `json`, `uuid`, `references`), translated to
  SQLite and PostgreSQL.
- **64-bit id:** `create_table :events, id: :bigint` gives an auto-incremented
  `bigint` id. On PostgreSQL, the `integer` id stops at 2,147,483,647.
- **Validated before running:** `boto db migrate` checks all the pending ones (types, options, names, tables, columns, FK
  types) and runs nothing if there is an error, with the file and the line.
- **Automatic rollback** for `create_table`, `add`, `index` and `references`;
  `up`/`down` and `execute` for the rest. Every file returns
  `Boto::Migration.define { }`; a `Sequel.migration` stops `boto db migrate`
  (see [Upgrading to 3.0]({{ '/guide/upgrading-to-3/' | relative_url }})).

## Generating

```bash
boto g model catalogo category 'name:string{80}'
boto g model catalogo product 'name:string{120}' 'price:decimal{10,2}' description:text? category:references
boto db migrate catalogo
```

- **One command, three files:** the model (with a test that checks the
  validation), the repository and the migration, all from the same list of
  fields. `--skip-repository`, `--skip-migration`, `--skip-tests` and `--force`.
- **Quotes around `{n}` and `{p,s}`:** without them, the shell expands the braces.
- **Without `boto-rb-data` in the Gemfile,** only the model is generated, with a warning.
- **Only HTTP projects have a database:** in a library (worker or spa), `boto g model`
  generates only the model and the test, and the note points to the project that
  keeps the data. There, `boto g repository sales product --model catalog/product`
  points to the model of the ref, and the migration comes from
  `boto g migration sales create_products 'name:string{120}' 'price:decimal{10,2}'`.
- **`references` across refs:** `product:references` looks for the model in the project
  and then in the refs (`catalog/product:references` when the name is in two of them).
  The FK is only added when a migration of the project itself creates the table; otherwise
  the column gets an index, and the generator warns.
- `boto g migration` and `boto g repository` remain for one-off cases;
  `boto db migrate | rollback [--steps N] | status [project]`; `boto test`
  migrates each project's test database before running.
