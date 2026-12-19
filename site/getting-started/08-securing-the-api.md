---
title: Securing the API
parent: Getting started
lang: en
permalink: /getting-started/securing-the-api/
nav_order: 8
---

# Securing the API

In this chapter you check the bearer authentication that the template already enables, make one route public with `skip :auth`, and write tests that cover the 401. You don't write any security logic: the plugins do the work, and the endpoint only declares the exception.

## Step 1: see the project's plugins

The `sales` plugins are in `config/plugins.rb`, which you read in chapter 3. There, `:auth` reads the tokens from the `API_TOKENS` variable. In the test environment, the fixed token comes from the environment file:

```ruby
# frozen_string_literal: true

# Tests use a fixed token; see test/test_helper.rb.
Boto::Plugin.configure do |plugin|
  plugin.use :auth, tokens: %w[test-token]
end
```
{: data-file="apps/sales/config/environments/test/plugins.rb" }

In development, the token is `dev-token` (chapter 5). Each environment has its own file.

## Step 2: test authentication in practice

Start the solution with `bin/dev`, inside `store/`. In the other terminal, the health route answers without a token, because `:health` runs before `:auth` and asks for no credentials:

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

A product route, without a token, answers 401:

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

With the right token, it answers 200:

```bash
curl -s -i -H "Authorization: Bearer dev-token" 127.0.0.1:3000/products/1
```

```text
HTTP/1.1 200 OK
...

{"id":1,"name":"Caneca","price":"19.9"}
```

With a wrong token, 401:

```bash
curl -s -i -H "Authorization: Bearer token-errado" 127.0.0.1:3000/products/1
```

```text
HTTP/1.1 401 Unauthorized
...

{"type":"about:blank","title":"Unauthorized","status":401}
```

And `POST /orders` without a token also answers 401:

```bash
curl -s -i -X POST -H "Content-Type: application/json" -d '{"product_id":1,"quantity":1}' 127.0.0.1:3000/orders
```

```text
HTTP/1.1 401 Unauthorized
...

{"type":"about:blank","title":"Unauthorized","status":401}
```

The headers were omitted with `...` where they are the same as in the previous block. The `www-authenticate: Bearer realm="Boto"` header appears in every 401.
{: .note }

## Step 3: make the list public

You want `GET /products` (the storefront) to work without a token, but `GET /products/1` to stay protected. The exception goes in the list endpoint, with `skip :auth`:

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

Before the change, the list also asks for a token. Now edit `apps/sales/src/endpoints/products/index.rb`, adding the `skip :auth` line:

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

The `skip :auth` applies only to this endpoint. `show` still requires a token, because it doesn't have the line.

With `bin/dev` running, the development reload picks up the change without restarting the server. Test the list again:

```bash
curl -s -i 127.0.0.1:3000/products
```

```text
HTTP/1.1 200 OK
content-type: application/json
...

[{"id":1,"name":"Caneca","price":"19.9"},{"id":2,"name":"Camiseta","price":"49.9"}]
```

`show` stays protected:

```bash
curl -s -i 127.0.0.1:3000/products/1
```

```text
HTTP/1.1 401 Unauthorized
content-type: application/problem+json
www-authenticate: Bearer realm="Boto"
...
```

In the `bin/dev` terminal, press `Ctrl-C` to stop.

## Step 4: add a Rack middleware

Boto speaks Rack, so any Rack middleware goes into the plugin stack with `plugin.rack`. To keep the client from downloading again a response it already has, use two middlewares that come with Rack itself: `Rack::ETag` puts an `etag` with a digest of the body in the response, and `Rack::ConditionalGet` answers `304 Not Modified`, with no body, when the client sends the same value in `If-None-Match`.

Edit `apps/sales/config/plugins.rb`, with the two `plugin.rack` lines right after `:health`:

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

The middleware goes in at the position of its line and runs before routing, like the global plugins. `Rack::ConditionalGet` comes first because it checks the `etag` that `Rack::ETag`, after it, puts in the response.

A file in `config/` is only read at boot. Start `bin/dev` again and ask for the list, which is public:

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

Ask again, sending the `etag` you got in `If-None-Match`:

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

The body does not come back: the client uses the one it already has. In the `bin/dev` terminal, press `Ctrl-C` to stop.

Falcon, Boto's server, already compresses the response (gzip) when the client asks for it, so you do not need `Rack::Deflater`. For environments, `plugin.remove` with the class and the care a third-party middleware needs, see [Rack middleware]({{ '/guide/plugins/#rack-middleware' | relative_url }}).
{: .note }

## Step 5: test the rule

The authentication tests sit next to the others. One checks that the list is public:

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

Another checks that creating an order requires a token:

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

Run the tests and the check:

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

The authentication tests only cover the two cases this tutorial shows. A real project also tests expired tokens, another user's token and the routes that must not be public.
{: .note }

**What happened.** The project's `:auth` protects every endpoint by default, and `skip` opts out of it only where you write it. The protection comes from a plugin, not from code of yours in each endpoint. See [Authentication]({{ '/guide/authentication/' | relative_url }}).
{: .note }

**Next chapter:** [A frontend]({{ '/getting-started/a-frontend/' | relative_url }}).
