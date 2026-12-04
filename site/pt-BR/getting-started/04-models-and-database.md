---
title: Models e banco de dados
parent: Primeiros passos
lang: pt-BR
permalink: /getting-started/models-and-database/
nav_order: 4
---

# Models e banco de dados

Neste capítulo você cria a library `catalog`, com o model de produto, e faz o `sales` referenciá-la. Depois você guarda os produtos e os pedidos no banco do `sales`, com migrations, e testa o isolamento: o `sales` usa o `catalog`, mas o `catalog` não pode usar o `sales`.

## Passo 1: criar a library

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

A library vive em `libs/`, não em `apps/`. Ela não tem endpoints nem banco: é código compartilhado.

## Passo 2: gerar o model do produto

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

O aviso é o ponto central: o `catalog` define o produto, mas quem guarda os dados é o projeto dono do banco, o `sales`.

```ruby
# frozen_string_literal: true

class Catalog::Product < Boto::Model
  field :name, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
end
```
{: data-file="libs/catalog/src/models/product.rb" }

## Passo 3: referenciar o catalog no sales

```bash
bin/boto ref sales catalog
```

```text
sales -> catalog
```

Agora o `sales` pode usar o `Catalog::` e o `catalog` continua sem enxergar o `sales`. Esse é o isolamento do Boto, e você o testa no passo 9.

```bash
bin/boto bundle
```

```text
Gemfile.projects is up to date
Bundle complete! 6 Gemfile dependencies, 42 gems now installed.
Use `bundle info [gemname]` to see where a bundled gem is installed.
```

## Passo 4: criar o repository de produtos

```bash
bin/boto g repository sales product --model catalog/product
```

```text
create apps/sales/src/repositories/product_repository.rb
create apps/sales/test/repositories/product_repository_test.rb
```

O repository é o que fala com o banco. Ele embrulha o model do `catalog` e diz a tabela:

```ruby
# frozen_string_literal: true

class Sales::ProductRepository < Boto::Repository
  entity Catalog::Product
  table :products
end
```
{: data-file="apps/sales/src/repositories/product_repository.rb" }

## Passo 5: criar a migration da tabela de produtos

```bash
bin/boto g migration sales create_products "name:string{120}" "price:decimal{10,2}"
```

```text
create apps/sales/db/migrations/20261204063002_create_products.rb
```

O nome do arquivo tem a data e a hora da geração. A sua vai ter outro número, mas o nome segue o mesmo padrão.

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

Antes de rodar, confira o estado das migrations:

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

## Passo 6: criar o model de pedido

O pedido aponta para um produto. Com `product:references`, o gerador faz a associação e a chave estrangeira:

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

Repare em `model: "Catalog::Product"`: a associação aponta para o model do `catalog`, que o `sales` referencia.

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

## Passo 7: checar o isolamento

```bash
bin/boto check
```

```text
No isolation violations in 2 projects
```

## Passo 8: rodar os testes gerados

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

Os testes gerados são placeholders: o corpo tem um `flunk`, que sempre falha, e a mensagem diz o que escrever. Por isso a suíte falha logo depois de gerada. É o comportamento esperado; o próximo passo escreve os corpos.
{: .note }

Escreva o corpo do teste de produto em `apps/sales/test/repositories/product_repository_test.rb`:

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

E o de pedido, em `apps/sales/test/repositories/order_repository_test.rb`:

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

`transaction(rollback: :always)` desfaz os dados no fim de cada teste, então eles não se acumulam no banco.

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

O `boto` também roda de dentro da pasta de um projeto. Lá, o projeto padrão é o da pasta, então `boto test` sem argumento testa só o `sales`:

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

## Passo 9: ver o isolamento quebrar

Para ver o isolamento na prática, crie temporariamente um arquivo na library `catalog` que usa o repository do `sales`:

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

O `check` falhou com exit 1, porque o `catalog` não declarou o `sales` como referência. Apague o arquivo e rode de novo:

```bash
rm libs/catalog/src/models/leak.rb
bin/boto check
```

```text
No isolation violations in 2 projects
```

**O que aconteceu.** O model `Catalog::Product` é compartilhado, mas a tabela e o repository são do `sales`, o projeto que guarda os dados. A referência no Botofile (`boto ref`) é o que libera o uso do `catalog` pelo `sales`, e o `boto check` pega qualquer uso fora dela. Veja [Banco de dados]({{ '/guide/database/' | relative_url }}) e [Solutions e projetos]({{ '/guide/solutions/' | relative_url }}).
{: .note }

**Próximo capítulo:** [Endpoints e schemas]({{ '/getting-started/endpoints-and-schemas/' | relative_url }}).
