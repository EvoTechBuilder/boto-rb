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
  repository :product_repository
  get "/products"
  skip :auth
  returns [Sales::ProductSchema]

  def call
    product_repository.all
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

## Passo 4: incluir um middleware Rack

O Boto fala Rack, então qualquer middleware Rack entra na pilha de plugins com `plugin.rack`. Para o cliente não baixar de novo uma resposta que já tem, use dois middlewares que vêm com o próprio Rack: o `Rack::ETag` põe na resposta um `etag` com o resumo do corpo, e o `Rack::ConditionalGet` responde `304 Not Modified`, sem corpo, quando o cliente manda o mesmo valor no `If-None-Match`.

Edite `apps/sales/config/plugins.rb`, com as duas linhas `plugin.rack` logo depois do `:health`:

```ruby
# frozen_string_literal: true

# Plugins of sales, in the order they run. Plugins of the endpoint (auth, rate_limit) always run after the
# routing, and the others run in the order of these lines. config/environments/<env>/plugins.rb changes their
# options or removes them. Secrets come from plugin.env (process, .env files) at boot.
Boto::Plugin.configure do |plugin|
  # Probes: GET /health/live (always 200) and GET /health/ready (503 while a check fails). No token needed.
  plugin.use :health
  # Answers 304 Not Modified when the client already has the response (If-None-Match with the ETag).
  plugin.rack Rack::ConditionalGet
  plugin.rack Rack::ETag
  # The cors plugin takes the origins Array itself (no lambda), so it is read once here at boot.
  plugin.use :cors, origins: plugin.env.fetch("CORS_ORIGINS", "").split(",")
  plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
  plugin.use :rate_limit, limit: 300, period: 60
end
```
{: data-file="apps/sales/config/plugins.rb" }

O middleware entra na posição da linha e roda antes do roteamento, como os plugins globais. O `Rack::ConditionalGet` vem antes porque confere o `etag` que o `Rack::ETag`, depois dele, põe na resposta.

Um arquivo de `config/` só é lido no boot. Suba o `bin/dev` de novo e peça a listagem, que é pública:

```bash
curl -s -i 127.0.0.1:3000/products
```

```text
HTTP/1.1 200 OK
content-type: application/json
...
etag: W/"b66069e294f29cab61f0a371677f5d12"
cache-control: max-age=0, private, must-revalidate
vary: accept-encoding
content-length: 83

[{"id":1,"name":"Caneca","price":"19.9"},{"id":2,"name":"Camiseta","price":"49.9"}]
```

Peça de novo, mandando o `etag` recebido no `If-None-Match`:

```bash
curl -s -i -H 'If-None-Match: W/"b66069e294f29cab61f0a371677f5d12"' 127.0.0.1:3000/products
```

```text
HTTP/1.1 304 Not Modified
...
etag: W/"b66069e294f29cab61f0a371677f5d12"
cache-control: max-age=0, private, must-revalidate
content-length: 0
```

O corpo não volta: o cliente usa o que já tem. No terminal do `bin/dev`, aperte `Ctrl-C` para parar.

O Falcon, o servidor do Boto, já comprime a resposta (gzip) quando o cliente pede, então você não precisa do `Rack::Deflater`. Para os ambientes, o `plugin.remove` com a classe e os cuidados com um middleware de terceiro, veja [Middlewares Rack]({{ '/guide/plugins/#middlewares-rack' | relative_url }}).
{: .note }

## Passo 5: testar a regra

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
  def test_post_orders_without_token_is401
    response = Rack::MockRequest.new(APP).post("/orders", input: %({"product_id":1,"quantity":1}),
                                                          "CONTENT_TYPE" => "application/json")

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

32 runs, 46 assertions, 0 failures, 0 errors, 0 skips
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
