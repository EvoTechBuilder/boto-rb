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
[Sequel](https://sequel.jeremyevans.net/), which stays hidden.

## Configuration

```bash
boto new loja                      # SQLite by default; --database postgres | mysql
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
| `sslmode`, `sslrootcert`, `connect_timeout`, `search_path`, `encoding`, `application_name` | PostgreSQL options. |
| `driver_options` | Hash passed as is to the driver, for the other libpq options. |

An unknown key stops the boot (`user` is called `username`). The messages
name the keys, never the values.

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
  `Float`, `BigDecimal`, `Boto::Boolean`, `Date`, `Time`, `Boto::Uuid`,
  `Boto::Json`, with `required:`, `min:`, `max:`, `pattern:`, `enum:`, `precision:` and
  `scale:`). The `new` and the `with` validate everything, without converting, and raise `Boto::Model::Invalid` with
  all the errors.
- **Immutable and by value**, like a `Data`: `with`, `==`, `to_h` and pattern
  matching.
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

- **`includes:` without N+1:** one query per relationship, never one per
  record.
- **Validation before the SQL:** `create` and `update` build the model first. The
  `id` (UUID v7, v4 or autoincrement) and the timestamps are filled in by the
  repository.
- **The boot checks each repository against the table:** columns, types and the
  repository of each relationship.
- **Database errors:** `UniqueViolation` and `ForeignKeyViolation`, without the values
  in the message.
- **Own query:** the private method `query { |dataset| ... }`.
- **Isolating a test:** `test_transaction` wraps the test and rolls back what it
  wrote. A `publish` after an operation's commit works inside it, as it does in
  production; a `publish` inside a `transaction` and `concurrently` are still
  refused. It cannot run inside another transaction. In `test/test_helper.rb`:

  ```ruby
  module RollbackEachTest
    def run(...) = Pedidos::OrderRepository.test_transaction { super }
  end
  Minitest::Test.prepend(RollbackEachTest)
  ```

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
  Postgres, SQLite and MySQL.
- **Validated before running:** `boto db migrate` checks all the pending ones (types, options, names, tables, columns, FK
  types) and runs nothing if there is an error, with the file and the line.
- **Automatic rollback** for `create_table`, `add`, `index` and `references`;
  `up`/`down` and `execute` for the rest. Old migrations in
  `Sequel.migration` keep running.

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
