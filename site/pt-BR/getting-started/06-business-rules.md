---
title: Regras de negócio
parent: Primeiros passos
lang: pt-BR
permalink: /getting-started/business-rules/
nav_order: 6
---

# Regras de negócio

Neste capítulo você cria um pedido. A regra (o produto precisa existir e a quantidade ser positiva) fica numa operation, `Sales::PlaceOrder`, e o endpoint `POST /orders` só chama a operation e traduz o resultado para HTTP.

## Passo 1: gerar a operation

```bash
bin/boto g operation sales place_order
```

```text
create apps/sales/src/operations/place_order.rb
create apps/sales/test/operations/place_order_test.rb
```

O gerador deixa a operation com um `raise`, como fez com os endpoints no capítulo 5:

```ruby
# frozen_string_literal: true

class Sales::PlaceOrder < Boto::Operation
  def call
    raise NotImplementedError, "Sales::PlaceOrder#call"
  end
end
```

## Passo 2: gerar os schemas e o endpoint do pedido

Um schema de entrada para o pedido, com o produto e a quantidade:

```bash
bin/boto g schema sales order_input "product_id:integer" "quantity:integer"
```

```text
create apps/sales/src/schemas/order_input_schema.rb
create apps/sales/test/schemas/order_input_schema_test.rb
```

E o schema de saída, com o `id` do pedido:

```bash
bin/boto g schema sales order "id:integer" "product_id:integer" "quantity:integer"
```

```text
create apps/sales/src/schemas/order_schema.rb
create apps/sales/test/schemas/order_schema_test.rb
```

Agora o endpoint. Como os dois schemas já existem, o gerador liga o `body` e o `returns` de primeira:

```bash
bin/boto g endpoint sales orders/create
```

```text
create apps/sales/src/endpoints/orders/create.rb
create apps/sales/test/endpoints/orders/create_test.rb
endpoint POST /orders  body: order_input  returns: order
```

## Passo 3: rodar os testes gerados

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

Seis falhas, todas nos placeholders gerados (`flunk`). Os testes de schema e de endpoint também são placeholders, e você escreve o corpo deles do mesmo jeito que os do capítulo 5. Os testes de operation e de endpoint de pedido estão no passo 6.

## Passo 4: escrever a regra de negócio

A operation valida o produto e a quantidade e só cria o pedido se as duas coisas passarem:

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

`repositories` declara vários repositories numa linha, como o `repository` faz com um nos endpoints.

Uma operation devolve um `Result`: `success` com o valor, ou `failure` com um código e uma mensagem. Ela não sabe nada de HTTP. Quem decide o status é o endpoint, no próximo passo.

## Passo 5: chamar a operation no endpoint

O endpoint recebe o `body`, chama `Sales::PlaceOrder.call` e traduz o resultado: produto inexistente vira 404, quantidade inválida vira 422:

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

Repare que o endpoint continua com o `body` declarado: o Boto valida a entrada antes, e a operation recebe um valor já tipado.

## Passo 6: testar a operation

O teste da operation cria um produto dentro de uma transação que é desfeita no fim, e testa os três caminhos: sucesso, produto inexistente e quantidade zero.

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

O teste do endpoint `POST /orders` segue a mesma ideia, com os três status: 200 para um pedido válido, 404 para produto inexistente e 422 para quantidade zero. Escreva o corpo em `apps/sales/test/endpoints/orders/create_test.rb`:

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

O teste usa `Rack::MockRequest`, então passa pela pilha de plugins sem subir servidor. O token é o do ambiente de teste (`test-token`).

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

## Passo 7: subir a solution e criar pedidos

Em um terminal, dentro de `store/`, rode `bin/dev`. No outro, chame a API. Os `curl` levam o token de desenvolvimento, como no capítulo 5.

Um pedido válido, com o produto `1` criado no capítulo 5:

```bash
curl -s -i --retry 30 --retry-connrefused --retry-delay 1 -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"product_id":1,"quantity":2}' 127.0.0.1:3000/orders
```

```text
HTTP/1.1 200 OK
...

{"id":1,"product_id":1,"quantity":2}
```

Um produto que não existe devolve 404, com a mensagem da operation:

```bash
curl -s -i -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"product_id":999,"quantity":1}' 127.0.0.1:3000/orders
```

```text
HTTP/1.1 404 Not Found
...

{"type":"about:blank","title":"Not Found","status":404,"detail":"product 999 does not exist"}
```

Uma quantidade zero devolve 422:

```bash
curl -s -i -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" -d '{"product_id":1,"quantity":0}' 127.0.0.1:3000/orders
```

```text
HTTP/1.1 422 Unprocessable Content
...

{"type":"about:blank","title":"Unprocessable Content","status":422,"errors":[{"param":"quantity","message":"quantity must be at least 1"}]}
```

No terminal do `bin/dev`, aperte `Ctrl-C`.

## Passo 8: rodar tudo, com e sem YJIT

Rode os testes de todos os projetos e o check:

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

O YJIT é o compilador JIT do Ruby. A suíte passa com ele ligado e desligado:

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

O `env -u RUBY_YJIT_ENABLE` tira a variável do ambiente, então o teste roda com o YJIT desligado. Nos dois casos, o resultado é o mesmo.
{: .note }

**O que aconteceu.** A operation concentra a regra e devolve um `Result`; o endpoint só traduz o resultado para HTTP. Isso deixa a regra testável sem subir servidor. Veja [Operations]({{ '/guide/operations/' | relative_url }}).
{: .note }

**Próximo capítulo:** [Testes]({{ '/getting-started/testing/' | relative_url }}).
