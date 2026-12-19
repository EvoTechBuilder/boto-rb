---
title: Endpoints and schemas
parent: Getting started
lang: en
permalink: /getting-started/endpoints-and-schemas/
nav_order: 5
---

# Endpoints and schemas

In this chapter you generate the product endpoints (list, show and create), the input and output schemas, and write the body of each one. You also see the 404 and 422 errors that Boto returns on its own.

## Step 1: see the generator options

```bash
bin/boto help generate
```

```text
Usage: boto generate <schema|model|endpoint|operation|repository|migration|view|component|storage|oidc-login> <project> <name> [args] [--skip-tests] [--force]

Generate a schema, model, endpoint, operation, repository, migration, view, component or oidc-login with its test

Options:
  --skip-tests            Do not generate the test file
  --force                 Overwrite files that already exist
...
Endpoint actions (the last part of the name; verb and path follow from it):
  index   GET     /products
  show    GET     /products/:id
  create  POST    /products
  update  PATCH   /products/:id
  destroy DELETE  /products/:id
  search  QUERY   /products/search
...
```

The last part of the endpoint name is the action: `index`, `show`, `create` and so on. It decides the verb and the route.

## Step 2: generate the endpoint with the wrong name

Try to generate the list endpoint with `products index`, separated by a space:

```bash
bin/boto g endpoint sales products index
```

```text
boto: Usage: boto generate endpoint <project> <name> [<verb> <path>] [param:type ...] [--body NAME] [--returns NAME] [--no-body] [--no-returns]
```

The command fails with exit 1. The endpoint name is a single argument, with the slash: `products/index`.

## Step 3: generate the three endpoints

```bash
bin/boto g endpoint sales products/index
```

```text
create apps/sales/src/endpoints/products/index.rb
create apps/sales/test/endpoints/products/index_test.rb
skip --returns [product] (no src/schemas/product_schema.rb)
endpoint GET /products
```

```bash
bin/boto g endpoint sales products/show
```

```text
create apps/sales/src/endpoints/products/show.rb
create apps/sales/test/endpoints/products/show_test.rb
skip --returns product (no src/schemas/product_schema.rb)
endpoint GET /products/:id
```

```bash
bin/boto g endpoint sales products/create
```

```text
create apps/sales/src/endpoints/products/create.rb
create apps/sales/test/endpoints/products/create_test.rb
skip --body product_input (no src/schemas/product_input_schema.rb)
skip --returns product (no src/schemas/product_schema.rb)
endpoint POST /products
```

The `skip` warnings appear because the schemas do not exist yet. The generator only links `returns` and `body` to schemas that are already in `src/schemas/`. Step 5 creates those schemas, and step 6 generates the endpoints again with them.

The generated endpoint looks like this, with the `raise` in place of the body:

```ruby
# frozen_string_literal: true

class Sales::Products::Create < Boto::Endpoint
  post "/products"

  def call
    raise NotImplementedError, "Sales::Products::Create#call"
  end
end
```
{: data-file="apps/sales/src/endpoints/products/create.rb" }

## Step 4: run the generated tests

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 6466

# Running:

......NotImplementedError: Sales::Products::Show#call
...
12 runs, 13 assertions, 3 failures, 0 errors, 0 skips
1 project tested, 1 failed
failed: sales
```

The generated tests call the endpoint, which has no body yet, so the `NotImplementedError` appears. This is the expected state before you write the logic.

## Step 5: create the schemas

Schemas describe what comes in and what goes out. The input schema has no `id`: whoever creates the product does not provide it. The output schema includes the `id`, which the database generates:

```bash
bin/boto g schema sales product_input "name:string{120}" "price:decimal{10,2}"
```

```text
create apps/sales/src/schemas/product_input_schema.rb
create apps/sales/test/schemas/product_input_schema_test.rb
```

```bash
bin/boto g schema sales product "id:integer" "name:string{120}" "price:decimal{10,2}"
```

```text
create apps/sales/src/schemas/product_schema.rb
create apps/sales/test/schemas/product_schema_test.rb
```

```ruby
# frozen_string_literal: true

class Sales::ProductInputSchema < Boto::Schema
  field :name, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
end
```
{: data-file="apps/sales/src/schemas/product_input_schema.rb" }

```ruby
# frozen_string_literal: true

class Sales::ProductSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 120
  field :price, BigDecimal, precision: 10, scale: 2
end
```
{: data-file="apps/sales/src/schemas/product_schema.rb" }

## Step 6: generate the endpoints again

With the schemas ready, run the generator again with `--force`. It overwrites the endpoint files, which are still in the skeleton form:

```bash
bin/boto g endpoint sales products/index --force
```

```text
create apps/sales/src/endpoints/products/index.rb
create apps/sales/test/endpoints/products/index_test.rb
endpoint GET /products  returns: [product]
```

```bash
bin/boto g endpoint sales products/show --force
```

```text
create apps/sales/src/endpoints/products/show.rb
create apps/sales/test/endpoints/products/show_test.rb
endpoint GET /products/:id  returns: product
```

```bash
bin/boto g endpoint sales products/create --force
```

```text
create apps/sales/src/endpoints/products/create.rb
create apps/sales/test/endpoints/products/create_test.rb
endpoint POST /products  body: product_input  returns: product
```

If you generate the schemas before the endpoints, you don't need `--force`: the generator already links `body` and `returns` the first time. The tutorial follows the order above on purpose, to show the `skip` warnings.

`--force` overwrites the whole file. That's why it comes here, before you write the bodies: after you write a body, run the generator with `--force` only if you want to erase it.
{: .note }

## Step 7: write the endpoint bodies

The generator leaves the `NotImplementedError` in place of the logic. You write the body by hand. Here are the three.

Show a product, with `find` and `not_found` when it does not exist:

```ruby
# frozen_string_literal: true

class Sales::Products::Show < Boto::Endpoint
  repository :product_repository
  get "/products/:id"
  param :id, Integer
  returns Sales::ProductSchema

  def call(id:)
    product_repository.find(id) or not_found
  end
end
```
{: data-file="apps/sales/src/endpoints/products/show.rb" }

Create a product, with the `body` already validated by the input schema:

```ruby
# frozen_string_literal: true

class Sales::Products::Create < Boto::Endpoint
  repository :product_repository
  post "/products"
  body Sales::ProductInputSchema
  returns Sales::ProductSchema

  def call(body:)
    product_repository.create(**body.to_h)
  end
end
```
{: data-file="apps/sales/src/endpoints/products/create.rb" }

List the products:

```ruby
# frozen_string_literal: true

class Sales::Products::Index < Boto::Endpoint
  repository :product_repository
  get "/products"
  returns [Sales::ProductSchema]

  def call
    product_repository.all
  end
end
```
{: data-file="apps/sales/src/endpoints/products/index.rb" }

`repository :product_repository` gives the endpoint a private `product_repository` method, which finds `Sales::ProductRepository` by the name. A name that matches no repository stops the boot.

The `call` receives the params as keyword args: `id:` in `show`, `body:` in `create`. Boto validates the input before `call`: an `id` that is not an integer or a `body` without `name` never reaches your logic.

The generated tests also need a body. The create one, for example, is in `apps/sales/test/endpoints/products/create_test.rb`:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::Products::CreateTest < Minitest::Test
  def test_post_products
    Sales::ProductRepository.test_transaction do
      input = %({"name":"Camiseta","price":"49.90"})

      response = Rack::MockRequest.new(APP).post("/products",
                                                 input:,
                                                 "CONTENT_TYPE" => "application/json",
                                                 "HTTP_AUTHORIZATION" => "Bearer test-token")

      assert_equal 200, response.status
      assert_equal "Camiseta", JSON.parse(response.body)["name"]
    end
  end

  def test_post_invalid_product_is422
    response = Rack::MockRequest.new(APP).post("/products",
                                               input: %({"price":"abc"}),
                                               "CONTENT_TYPE" => "application/json",
                                               "HTTP_AUTHORIZATION" => "Bearer test-token")

    assert_equal 422, response.status
  end
end
```
{: data-file="apps/sales/test/endpoints/products/create_test.rb" }

The schema tests check the schema on its own, without HTTP: `coerce` turns the input into the schema's object, or raises `Boto::Types::Invalid`. The input schema, in `apps/sales/test/schemas/product_input_schema_test.rb`:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::ProductInputSchemaTest < Minitest::Test
  def test_coerces_a_valid_input
    input = Sales::ProductInputSchema.coerce("name" => "Caneca", "price" => "19.90")

    assert_equal "Caneca", input.name
    assert_equal BigDecimal("19.90"), input.price
  end

  def test_rejects_an_invalid_input
    assert_raises(Boto::Types::Invalid) { Sales::ProductInputSchema.coerce("price" => "abc") }
  end
end
```
{: data-file="apps/sales/test/schemas/product_input_schema_test.rb" }

And the output schema, in `apps/sales/test/schemas/product_schema_test.rb`:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::ProductSchemaTest < Minitest::Test
  def test_coerces_a_valid_input
    product = Sales::ProductSchema.coerce("id" => 1, "name" => "Caneca", "price" => "19.90")

    assert_equal 1, product.id
    assert_equal "Caneca", product.name
  end

  def test_rejects_an_invalid_input
    assert_raises(Boto::Types::Invalid) { Sales::ProductSchema.coerce("id" => "abc", "name" => "Caneca", "price" => "19.90") }
  end
end
```
{: data-file="apps/sales/test/schemas/product_schema_test.rb" }

The other endpoint tests (`index` and `show`) follow the same pattern. Replace the `flunk` in each of them with an assertion like these.

## Step 8: start the solution and call the API

From here on, the `curl` commands carry a token. The `webapi` template already enables `:auth`, and in the development environment the fixed token is `dev-token`. It is in `config/environments/development/plugins.rb`, which came with the project in chapter 3:

```ruby
# frozen_string_literal: true

# Development: a fixed token keeps boto run working without API_TOKENS.
Boto::Plugin.configure do |plugin|
  plugin.use :auth, tokens: %w[dev-token]
end
```
{: data-file="apps/sales/config/environments/development/plugins.rb" }

Without the header `Authorization: Bearer dev-token`, the routes answer 401. All the `curl` commands in this chapter send that header, which is why they are longer than the ones in chapter 3.
{: .note }

In a terminal, inside `store/`, start the solution:

```bash
bin/dev
```

In the other terminal, create a product:

```bash
curl -s -i --retry 30 --retry-connrefused --retry-delay 1 -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"name":"Caneca","price":"19.90"}' 127.0.0.1:3000/products
```

```text
HTTP/1.1 200 OK
...

{"id":1,"name":"Caneca","price":"19.9"}
```

Create a second product:

```bash
curl -s -i -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"name":"Camiseta","price":"49.90"}' 127.0.0.1:3000/products
```

```text
HTTP/1.1 200 OK
...

{"id":2,"name":"Camiseta","price":"49.9"}
```

List the products:

```bash
curl -s -i -H "Authorization: Bearer dev-token" 127.0.0.1:3000/products
```

```text
HTTP/1.1 200 OK
...

[{"id":1,"name":"Caneca","price":"19.9"},{"id":2,"name":"Camiseta","price":"49.9"}]
```

Look up a product by its id:

```bash
curl -s -i -H "Authorization: Bearer dev-token" 127.0.0.1:3000/products/1
```

```text
HTTP/1.1 200 OK
...

{"id":1,"name":"Caneca","price":"19.9"}
```

An id that does not exist returns 404, and the body comes from the `not_found` in `show`:

```bash
curl -s -i -H "Authorization: Bearer dev-token" 127.0.0.1:3000/products/99
```

```text
HTTP/1.1 404 Not Found
...

{"type":"about:blank","title":"Not Found","status":404}
```

A body that does not pass the input schema returns 422, with the list of errors per field. The price `abc` is not a decimal, and `name` is missing:

```bash
curl -s -i -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"price":"abc"}' 127.0.0.1:3000/products
```

```text
HTTP/1.1 422 Unprocessable Content
...

{"type":"about:blank","title":"Unprocessable Content","status":422,"errors":[{"param":"name","message":"is required"},{"param":"price","message":"must be a decimal"}]}
```

An id that is not an integer also returns 422, because `param :id, Integer` fails before `call`:

```bash
curl -s -i -H "Authorization: Bearer dev-token" 127.0.0.1:3000/products/abc
```

```text
HTTP/1.1 422 Unprocessable Content
...

{"type":"about:blank","title":"Unprocessable Content","status":422,"errors":[{"param":"id","message":"must be an Integer"}]}
```

The headers were omitted with `...` to fit the page. Notice that the price comes back as `"19.9"`, as the output schema returns it.
{: .note }

In the `bin/dev` terminal, press `Ctrl-C` to stop.

## Step 9: run the tests and the check

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 27863

# Running:

..................

Finished in 0.011561s, 1556.9587 runs/s, 2162.4427 assertions/s.

18 runs, 25 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

```bash
bin/boto test catalog
```

```text
== catalog
Run options: --seed 4649

# Running:

.....

Finished in 0.001427s, 3503.8543 runs/s, 3503.8543 assertions/s.

5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

```bash
bin/boto check
```

```text
No isolation violations in 2 projects
```

**What happened.** The generator created the endpoint skeleton, the schema validated the input and output, and `call` was left with only the logic. The 404 and 422 errors came from Boto, with no code from you. See [Endpoints]({{ '/guide/endpoints/' | relative_url }}) and [Schemas]({{ '/guide/schemas/' | relative_url }}).
{: .note }

**Next chapter:** [Business rules]({{ '/getting-started/business-rules/' | relative_url }}).
