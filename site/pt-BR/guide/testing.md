---
title: Testes
parent: Guia
lang: pt-BR
permalink: /guide/testing/
nav_order: 20
---

# Testes

Os testes ficam dentro de cada projeto, com [Minitest](https://github.com/minitest/minitest), e o `boto test` roda todos.

```bash
boto test               # todos os projetos
boto test pedidos       # um projeto
boto test --affected    # só os projetos afetados desde a main
```

## Endpoint testado chamando `call` direto

Um endpoint é testado chamando `call` direto, sem servidor:

```ruby
require "test_helper"

class Pedidos::Users::ShowTest < Minitest::Test
  def test_returns_the_user
    assert_equal "Ana", Pedidos::Users::Show.new.call(id: 1)[:name]
  end
end
```
{: data-file="apps/pedidos/test/endpoints/users/show_test.rb" }

## Pilha completa

Para testar a pilha completa (roteamento, params e plugins), o `test_helper.rb` gerado expõe o app do projeto como `APP`, para usar com `Rack::MockRequest`:

```ruby
response = Rack::MockRequest.new(APP).get("/users/1", "HTTP_AUTHORIZATION" => "Bearer test-token")
assert_equal 200, response.status
```
