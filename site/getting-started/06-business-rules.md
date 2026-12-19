---
title: Business rules
parent: Getting started
lang: en
permalink: /getting-started/business-rules/
nav_order: 6
---

# Business rules

In this chapter you create an order. The rule (the product must exist and the quantity must be positive) lives in an operation, `Sales::PlaceOrder`, and the `POST /orders` endpoint only calls the operation and translates the result to HTTP.

## Step 1: generate the operation

```bash
bin/boto g operation sales place_order
```

```text
create apps/sales/src/operations/place_order.rb
create apps/sales/test/operations/place_order_test.rb
```

The generator leaves the operation with a `raise`, as it did with the endpoints in chapter 5:

```ruby
# frozen_string_literal: true

class Sales::PlaceOrder < Boto::Operation
  def call
    raise NotImplementedError, "Sales::PlaceOrder#call"
  end
end
```

## Step 2: generate the order schemas and endpoint

An input schema for the order, with the product and the quantity:

```bash
bin/boto g schema sales order_input "product_id:integer" "quantity:integer"
```

```text
create apps/sales/src/schemas/order_input_schema.rb
create apps/sales/test/schemas/order_input_schema_test.rb
```

And the output schema, with the order's `id`:

```bash
bin/boto g schema sales order "id:integer" "product_id:integer" "quantity:integer"
```

```text
create apps/sales/src/schemas/order_schema.rb
create apps/sales/test/schemas/order_schema_test.rb
```

Now the endpoint. Since both schemas already exist, the generator links `body` and `returns` right away:

```bash
bin/boto g endpoint sales orders/create
```

```text
create apps/sales/src/endpoints/orders/create.rb
create apps/sales/test/endpoints/orders/create_test.rb
endpoint POST /orders  body: order_input  returns: order
```

## Step 3: run the generated tests

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 22905

# Running:

FF.....F......F..FF.....

Finished in 0.009713s, 2470.9153 runs/s, 3191.5989 assertions/s.

  1) Failure:
Sales::OrderSchemaTest#test_rejects_an_invalid_input [test/schemas/order_schema_test.rb:11]:
assert_raises(Boto::Types::Invalid) { Sales::OrderSchema.coerce(...) } with an invalid input

...

24 runs, 31 assertions, 6 failures, 0 errors, 0 skips
1 project tested, 1 failed
failed: sales
```

Six failures, all in the generated placeholders (`flunk`). The schema and endpoint tests are placeholders too, and you write their bodies the same way as in chapter 5. The operation and order endpoint tests are in step 6.

## Step 4: write the business rule

The operation validates the product and the quantity, and creates the order only if both pass:

```ruby
# frozen_string_literal: true

class Sales::PlaceOrder < Boto::Operation
  repositories :product_repository, :order_repository

  def call
    unless product_repository.find(input.product_id)
      return failure(:product_not_found,
                     "product #{input.product_id} does not exist")
    end
    return failure(:invalid_quantity, "quantity must be at least 1") unless input.quantity.positive?

    order_repository.create(product_id: input.product_id, quantity: input.quantity)
  end
end
```
{: data-file="apps/sales/src/operations/place_order.rb" }

`repositories` declares several repositories in one line, as `repository` does for one in the endpoints.

An operation returns a `Result`: `success` with the value, or `failure` with a code and a message. It knows nothing about HTTP. The endpoint decides the status, in the next step.

## Step 5: call the operation from the endpoint

The endpoint receives the `body`, calls `Sales::PlaceOrder.call` and translates the result: a product that does not exist becomes 404, and an invalid quantity becomes 422:

```ruby
# frozen_string_literal: true

class Sales::Orders::Create < Boto::Endpoint
  post "/orders"
  body Sales::OrderInputSchema
  returns Sales::OrderSchema

  def call(body:)
    result = Sales::PlaceOrder.call(body)
    return result.value if result.success?

    not_found(result.failure.message) if result.failure.code == :product_not_found

    unprocessable([{ param: "quantity", message: result.failure.message }])
  end
end
```
{: data-file="apps/sales/src/endpoints/orders/create.rb" }

The endpoint keeps the declared `body`: Boto validates the input first, so the operation receives an already typed value.

## Step 6: test the operation

The operation test creates a product inside a transaction that is undone at the end, and tests the three paths: success, a product that does not exist and a zero quantity.

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::PlaceOrderTest < Minitest::Test
  def test_call
    Sales::ProductRepository.test_transaction do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      input = Sales::OrderInputSchema.coerce("product_id" => product.id, "quantity" => 2)

      result = Sales::PlaceOrder.call(input)

      assert_predicate result, :success?
      assert_equal 2, result.value.quantity
    end
  end

  def test_fails_when_the_product_does_not_exist
    input = Sales::OrderInputSchema.coerce("product_id" => 999_999, "quantity" => 1)

    result = Sales::PlaceOrder.call(input)

    assert_predicate result, :failure?
    assert_equal :product_not_found, result.failure.code
  end

  def test_fails_when_the_quantity_is_not_positive
    Sales::ProductRepository.test_transaction do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))
      input = Sales::OrderInputSchema.coerce("product_id" => product.id, "quantity" => 0)

      result = Sales::PlaceOrder.call(input)

      assert_equal :invalid_quantity, result.failure.code
    end
  end
end
```
{: data-file="apps/sales/test/operations/place_order_test.rb" }

The test for the `POST /orders` endpoint follows the same idea, with three statuses: 200 for a valid order, 404 for a missing product and 422 for a zero quantity. Write the body in `apps/sales/test/endpoints/orders/create_test.rb`:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::Orders::CreateTest < Minitest::Test
  def post_order(input)
    Rack::MockRequest.new(APP).post("/orders", input:, "CONTENT_TYPE" => "application/json",
                                               "HTTP_AUTHORIZATION" => "Bearer test-token")
  end

  def test_post_orders
    Sales::ProductRepository.test_transaction do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = post_order(%({"product_id":#{product.id},"quantity":2}))

      assert_equal 200, response.status
      assert_equal 2, JSON.parse(response.body)["quantity"]
    end
  end

  def test_post_orders_for_a_missing_product_is404
    response = post_order(%({"product_id":999999,"quantity":1}))

    assert_equal 404, response.status
  end

  def test_post_orders_with_zero_quantity_is422
    Sales::ProductRepository.test_transaction do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      response = post_order(%({"product_id":#{product.id},"quantity":0}))

      assert_equal 422, response.status
    end
  end
end
```
{: data-file="apps/sales/test/endpoints/orders/create_test.rb" }

The test uses `Rack::MockRequest`, so it goes through the plugin stack without starting a server. The token is the test environment's (`test-token`).

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 36836

# Running:

............................

Finished in 0.007133s, 3925.4171 runs/s, 5607.7387 assertions/s.

28 runs, 42 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

## Step 7: start the solution and create orders

In a terminal, inside `store/`, run `bin/dev`. In the other one, call the API. The `curl` commands carry the development token, as in chapter 5.

A valid order, with the product `1` created in chapter 5:

```bash
curl -s -i --retry 30 --retry-connrefused --retry-delay 1 -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"product_id":1,"quantity":2}' 127.0.0.1:3000/orders
```

```text
HTTP/1.1 200 OK
...

{"id":1,"product_id":1,"quantity":2}
```

A product that does not exist returns 404, with the operation's message:

```bash
curl -s -i -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"product_id":999,"quantity":1}' 127.0.0.1:3000/orders
```

```text
HTTP/1.1 404 Not Found
...

{"type":"about:blank","title":"Not Found","status":404,"detail":"product 999 does not exist"}
```

A zero quantity returns 422:

```bash
curl -s -i -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"product_id":1,"quantity":0}' 127.0.0.1:3000/orders
```

```text
HTTP/1.1 422 Unprocessable Content
...

{"type":"about:blank","title":"Unprocessable Content","status":422,"errors":[{"param":"quantity","message":"quantity must be at least 1"}]}
```

In the `bin/dev` terminal, press `Ctrl-C`.

## Step 8: run everything, with and without YJIT

Run the tests of all the projects and the check:

```bash
bin/boto test
```

```text
== catalog
Run options: --seed 17516

# Running:

.....

5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
== sales
Run options: --seed 36836

# Running:

............................

28 runs, 42 assertions, 0 failures, 0 errors, 0 skips
2 projects tested, 0 failed
```

```bash
bin/boto check
```

```text
No isolation violations in 2 projects
```

YJIT is Ruby's JIT compiler. The suite passes with it both on and off:

```bash
RUBY_YJIT_ENABLE=1 bin/boto test
```

```text
== catalog
...
5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
== sales
...
28 runs, 42 assertions, 0 failures, 0 errors, 0 skips
2 projects tested, 0 failed
```

```bash
env -u RUBY_YJIT_ENABLE bin/boto test
```

```text
== catalog
...
5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
== sales
...
28 runs, 42 assertions, 0 failures, 0 errors, 0 skips
2 projects tested, 0 failed
```

The `env -u RUBY_YJIT_ENABLE` removes the variable from the environment, so the tests run with YJIT off. In both cases, the result is the same.
{: .note }

**What happened.** The operation holds the rule and returns a `Result`; the endpoint only translates the result to HTTP. That makes the rule testable without starting a server. See [Operations]({{ '/guide/operations/' | relative_url }}).
{: .note }

**Next chapter:** [Testing]({{ '/getting-started/testing/' | relative_url }}).
