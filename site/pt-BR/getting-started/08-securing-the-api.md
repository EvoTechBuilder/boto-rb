---
title: Protegendo a API
parent: Primeiros passos
lang: pt-BR
permalink: /getting-started/securing-the-api/
nav_order: 8
---

# Protegendo a API

Neste capítulo você confere a autenticação bearer que o template já liga, faz uma rota ficar pública com `skip :auth` e escreve testes que cobrem o 401. Você não escreve nenhuma lógica de segurança: os plugins fazem o trabalho, e o endpoint só declara a exceção.

## Passo 1: ver os plugins do projeto

Os plugins do `sales` estão em `config/plugins.rb`, que você leu no capítulo 3. Ali o `:auth` lê os tokens da variável `API_TOKENS`. No ambiente de teste, o token fixo vem do arquivo de ambiente:

```ruby
# frozen_string_literal: true

# Tests use a fixed token; see test/test_helper.rb.
Boto::Plugin.configure do |plugin|
  plugin.use :auth, tokens: %w[test-token]
end
```
{: data-file="apps/sales/config/environments/test/plugins.rb" }

No desenvolvimento, o token é `dev-token` (capítulo 5). Cada ambiente tem o seu arquivo.

## Passo 2: testar a autenticação na prática

Suba a solution com `bin/dev`, em `store/`. No outro terminal, a rota de saúde responde sem token, porque o `:health` vem antes do `:auth` e não pede credenciais:

```bash
curl -s -i --retry 30 --retry-connrefused --retry-delay 1 127.0.0.1:3000/health/live
```

```text
HTTP/1.1 200 OK
content-type: application/json
vary: accept-encoding
content-length: 15

{"status":"ok"}
```

Uma rota de produto, sem token, responde 401:

```bash
curl -s -i 127.0.0.1:3000/products/1
```

```text
HTTP/1.1 401 Unauthorized
content-type: application/problem+json
www-authenticate: Bearer realm="Boto"
vary: accept-encoding
content-length: 58

{"type":"about:blank","title":"Unauthorized","status":401}
```

Com o token certo, ela responde 200:

```bash
curl -s -i -H "Authorization: Bearer dev-token" 127.0.0.1:3000/products/1
```

```text
HTTP/1.1 200 OK
...

{"id":1,"name":"Caneca","price":"19.9"}
```

Com um token errado, 401:

```bash
curl -s -i -H "Authorization: Bearer token-errado" 127.0.0.1:3000/products/1
```

```text
HTTP/1.1 401 Unauthorized
...

{"type":"about:blank","title":"Unauthorized","status":401}
```

E o `POST /orders` sem token também responde 401:

```bash
curl -s -i -X POST -H "Content-Type: application/json" -d '{"product_id":1,"quantity":1}' 127.0.0.1:3000/orders
```

```text
HTTP/1.1 401 Unauthorized
...

{"type":"about:blank","title":"Unauthorized","status":401}
```

Os cabeçalhos foram omitidos com `...` onde são iguais aos do bloco anterior. O `www-authenticate: Bearer realm="Boto"` aparece em todo 401.
{: .note }

## Passo 3: deixar a listagem pública

Você quer que `GET /products` (a vitrine) funcione sem token, mas que `GET /products/1` continue protegido. A exceção vai no endpoint da listagem, com `skip :auth`:

```bash
curl -s -i 127.0.0.1:3000/products
```

```text
HTTP/1.1 401 Unauthorized
content-type: application/problem+json
www-authenticate: Bearer realm="Boto"
vary: accept-encoding
content-length: 58

{"type":"about:blank","title":"Unauthorized","status":401}
```

Antes da mudança, a listagem também pede token. Agora edite `apps/sales/src/endpoints/products/index.rb`, acrescentando a linha `skip :auth`:

```ruby
# frozen_string_literal: true

class Sales::Products::Index < Boto::Endpoint
  get "/products"
  skip :auth
  returns [Sales::ProductSchema]

  def call
    Sales::ProductRepository.all
  end
end
```
{: data-file="apps/sales/src/endpoints/products/index.rb" }

O `skip :auth` vale só para este endpoint. O `show` continua exigindo token, porque ele não tem a linha.

Com o `bin/dev` rodando, o reload de desenvolvimento pega a mudança sem reiniciar o servidor. Teste a listagem de novo:

```bash
curl -s -i 127.0.0.1:3000/products
```

```text
HTTP/1.1 200 OK
content-type: application/json
...

[{"id":1,"name":"Caneca","price":"19.9"},{"id":2,"name":"Camiseta","price":"49.9"}]
```

O `show` continua protegido:

```bash
curl -s -i 127.0.0.1:3000/products/1
```

```text
HTTP/1.1 401 Unauthorized
content-type: application/problem+json
www-authenticate: Bearer realm="Boto"
...
```

No terminal do `bin/dev`, aperte `Ctrl-C` para parar.

## Passo 4: testar a regra

Os testes de autenticação ficam ao lado dos outros. Um confere que a listagem é pública:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::Products::IndexAuthTest < Minitest::Test
  def test_get_products_without_token_is_public
    response = Rack::MockRequest.new(APP).get("/products")

    assert_equal 200, response.status
  end
end
```
{: data-file="apps/sales/test/endpoints/products/index_auth_test.rb" }

E outro confere que a criação de pedido exige token:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::Orders::CreateAuthTest < Minitest::Test
  def test_post_orders_without_token_is_401
    response = Rack::MockRequest.new(APP).post("/orders", input: %({"product_id":1,"quantity":1}), "CONTENT_TYPE" => "application/json")

    assert_equal 401, response.status
  end
end
```
{: data-file="apps/sales/test/endpoints/orders/create_auth_test.rb" }

Rode os testes e o check:

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 28935

# Running:

................................

Finished in 0.013279s, 2409.8200 runs/s, 3313.5025 assertions/s.

32 runs, 44 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

```bash
bin/boto check
```

```text
No isolation violations in 2 projects
```

Os testes de autenticação só cobrem os dois casos que o tutorial mostra. Um projeto de verdade também testa token expirado, token de outro usuário e as rotas que não podem ser públicas.
{: .note }

**O que aconteceu.** O `:auth` do projeto protege todos os endpoints por padrão, e o `skip` abre mão dele só onde você escreve. A proteção vem de um plugin, não de código seu em cada endpoint. Veja [Autenticação]({{ '/guide/authentication/' | relative_url }}).
{: .note }

**Próximo capítulo:** [Um frontend]({{ '/getting-started/a-frontend/' | relative_url }}).
