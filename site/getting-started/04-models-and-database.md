---
title: Models and the database
parent: Getting started
lang: en
permalink: /getting-started/models-and-database/
nav_order: 4
---

# Models and the database

In this chapter you create the `catalog` library, with the product model, and make `sales` reference it. Then you store the products and orders in the `sales` database, with migrations, and test isolation: `sales` uses `catalog`, but `catalog` cannot use `sales`.

## Step 1: create the library

```bash
bin/boto add library catalog
```

```text
create libs/catalog/src/models/.keep
create libs/catalog/src/operations/.keep
create libs/catalog/src/schemas/.keep
create libs/catalog/test/test_helper.rb
create libs/catalog/Gemfile
update Botofile
update Gemfile.projects
Run boto bundle to install the project's gems.
```

The library lives in `libs/`, not in `apps/`. It has no endpoints and no database: it is shared code.

## Step 2: generate the product model

```bash
bin/boto g model catalog product "name:string{120}" "price:decimal{10,2}"
```

```text
create libs/catalog/src/models/product.rb
create libs/catalog/test/models/product_test.rb
note: catalog is a library, so its models have no table. Store them in the
      project that owns the data:
        boto g repository <project> product --model catalog/product
```

The warning is the key point: `catalog` defines the product, but the project that owns the database, `sales`, is the one that stores the data.

```ruby
# frozen_string_literal: true

class Catalog::Product < Boto::Model
  field :name, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
end
```
{: data-file="libs/catalog/src/models/product.rb" }

## Step 3: reference catalog from sales

```bash
bin/boto ref sales catalog
```

```text
sales -> catalog
```

Now `sales` can use `Catalog::`, and `catalog` still cannot see `sales`. That is Boto's isolation, and you test it in step 9.

```bash
bin/boto bundle
```

```text
Gemfile.projects is up to date
Bundle complete! 6 Gemfile dependencies, 42 gems now installed.
Use `bundle info [gemname]` to see where a bundled gem is installed.
```

## Step 4: create the product repository

```bash
bin/boto g repository sales product --model catalog/product
```

```text
create apps/sales/src/repositories/product_repository.rb
create apps/sales/test/repositories/product_repository_test.rb
```

The repository is what talks to the database. It wraps the `catalog` model and sets the table:

```ruby
# frozen_string_literal: true

class Sales::ProductRepository < Boto::Repository
  entity Catalog::Product
  table :products
end
```
{: data-file="apps/sales/src/repositories/product_repository.rb" }

## Step 5: create the migration for the products table

```bash
bin/boto g migration sales create_products "name:string{120}" "price:decimal{10,2}"
```

```text
create apps/sales/db/migrations/20261204063002_create_products.rb
```

The file name has the date and time of generation. Yours will have another number, but the name follows the same pattern.

```ruby
# frozen_string_literal: true

Boto::Migration.define do
  create_table :products do |t|
    t.string :name, null: false, size: 120
    t.decimal :price, null: false, precision: 10, scale: 2
  end
end
```
{: data-file="apps/sales/db/migrations/20261204063002_create_products.rb" }

Before running it, check the state of the migrations:

```bash
bin/boto db status
```

```text
sales  down  20261204063002_create_products.rb
```

```bash
bin/boto db migrate
```

```text
sales: migrated 20261204063002_create_products.rb
```

```bash
bin/boto db status
```

```text
sales  up    20261204063002_create_products.rb
```

## Step 6: create the order model

An order points to a product. With `product:references`, the generator creates the association and the foreign key:

```bash
bin/boto g model sales order "product:references" "quantity:integer"
```

```text
create apps/sales/src/models/order.rb
create apps/sales/test/models/order_test.rb
create apps/sales/src/repositories/order_repository.rb
create apps/sales/test/repositories/order_repository_test.rb
create apps/sales/db/migrations/20261204063003_create_orders.rb
model Sales::Order  table orders  id: integer  belongs_to: product
```

```ruby
# frozen_string_literal: true

class Sales::Order < Boto::Model
  belongs_to :product, model: "Catalog::Product"
  field :quantity, Integer
end
```
{: data-file="apps/sales/src/models/order.rb" }

Notice `model: "Catalog::Product"`: the association points to the model in `catalog`, which `sales` references.

```ruby
# frozen_string_literal: true

Boto::Migration.define do
  create_table :orders do |t|
    t.references :product
    t.integer :quantity, null: false
  end
end
```
{: data-file="apps/sales/db/migrations/20261204063003_create_orders.rb" }

```bash
bin/boto db migrate
```

```text
sales: migrated 20261204063003_create_orders.rb
```

```bash
bin/boto db status
```

```text
sales  up    20261204063002_create_products.rb
sales  up    20261204063003_create_orders.rb
```

## Step 7: check isolation

```bash
bin/boto check
```

```text
No isolation violations in 2 projects
```

## Step 8: run the generated tests

```bash
bin/boto test sales
```

```text
sales: migrated 20261204063002_create_products.rb
sales: migrated 20261204063003_create_orders.rb
== sales
Run options: --seed 33762

# Running:

.......FF

Finished in 0.002598s, 3464.2032 runs/s, 3849.1147 assertions/s.

  1) Failure:
Sales::ProductRepositoryTest#test_create_and_find [test/repositories/product_repository_test.rb:7]:
inside Sales::ProductRepository.transaction(rollback: :always) { ... }, create a record and assert it is found

  2) Failure:
...
9 runs, 10 assertions, 2 failures, 0 errors, 0 skips
1 project tested, 1 failed
failed: sales
```

The generated tests are placeholders: the body has a `flunk`, which always fails, and the message says what to write. That is why the suite fails right after it is generated. This is the expected behavior; the next step writes the bodies.
{: .note }

Write the body of the product test in `apps/sales/test/repositories/product_repository_test.rb`:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::ProductRepositoryTest < Minitest::Test
  def test_create_and_find
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      assert_equal "Caneca", Sales::ProductRepository.find!(product.id).name
    end
  end
end
```
{: data-file="apps/sales/test/repositories/product_repository_test.rb" }

And the order one, in `apps/sales/test/repositories/order_repository_test.rb`:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::OrderRepositoryTest < Minitest::Test
  def test_create_and_find
    Sales::OrderRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      order = Sales::OrderRepository.create(product_id: product.id, quantity: 2)

      assert_equal 2, Sales::OrderRepository.find!(order.id).quantity
    end
  end
end
```
{: data-file="apps/sales/test/repositories/order_repository_test.rb" }

`transaction(rollback: :always)` undoes the data at the end of each test, so the data does not pile up in the database.

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 25454

# Running:

.........

Finished in 0.004918s, 1830.0122 runs/s, 2033.3469 assertions/s.

9 runs, 10 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

```bash
bin/boto test catalog
```

```text
== catalog
Run options: --seed 24025

# Running:

.....

Finished in 0.001644s, 3041.3625 runs/s, 3041.3625 assertions/s.

5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

`boto` also runs from inside a project's folder. There, the default project is the folder's, so `boto test` with no argument tests only `sales`:

```bash
cd apps/sales && boto test
```

```text
== sales
Run options: --seed 45620

# Running:

.........

Finished in 0.002921s, 3081.1366 runs/s, 3423.4851 assertions/s.

9 runs, 10 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

## Step 9: see isolation break

To see isolation in practice, temporarily create a file in the `catalog` library that uses the `sales` repository:

```bash
printf "%s\n" "# frozen_string_literal: true" "" "class Catalog::Leak" "  REPO = Sales::ProductRepository" "end" > libs/catalog/src/models/leak.rb
```

```bash
bin/boto check
```

```text
project "catalog" uses projects it does not reference:
  libs/catalog/src/models/leak.rb:4  Sales::ProductRepository  (sales is not in refs)
Fix: boto ref catalog sales
```

`check` failed with exit 1, because `catalog` did not declare `sales` as a reference. Delete the file and run it again:

```bash
rm libs/catalog/src/models/leak.rb
bin/boto check
```

```text
No isolation violations in 2 projects
```

**What happened.** The `Catalog::Product` model is shared, but the table and the repository belong to `sales`, the project that stores the data. The reference in the Botofile (`boto ref`) is what allows `sales` to use `catalog`, and `boto check` catches any use outside of it. See [Database]({{ '/guide/database/' | relative_url }}) and [Solutions and projects]({{ '/guide/solutions/' | relative_url }}).
{: .note }

**Next chapter:** [Endpoints and schemas]({{ '/getting-started/endpoints-and-schemas/' | relative_url }}).
