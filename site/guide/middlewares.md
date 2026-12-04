---
title: Middlewares
parent: Guide
lang: en
permalink: /guide/middlewares/
nav_order: 13
---

# Middlewares

For your own code that runs around the request (request id, timing,
audit), without writing a plugin, inherit from `Boto::Middleware`. It is a
regular Rack middleware: it receives the `env`, continues with `call_next(env)` and returns the
triple `[status, headers, body]`.

```ruby
class Pedidos::Middlewares::RequestId < Boto::Middleware
  def call(env)
    id = env["HTTP_X_REQUEST_ID"] ||= SecureRandom.uuid
    status, headers, body = call_next(env)
    [status, headers.merge("x-request-id" => id), body]
  end
end
```
{: data-file="apps/pedidos/src/middlewares/request_id.rb" }

```ruby
Boto.configure do |app|
  app.middleware [Pedidos::Middlewares::RequestId, Pedidos::Middlewares::Timing]
end
```
{: data-file="apps/pedidos/config/app.rb" }

```ruby
class Pedidos::Orders::Create < Boto::Endpoint
  post "/orders"
  middleware Pedidos::Middlewares::Audit, action: "create_order"
  # ...
end
```
{: data-file="apps/pedidos/src/endpoints/orders/create.rb" }

- `app.middleware` receives an array and runs the middlewares in its order: the
  first one sees the request first and the response last. A new call in
  `config/environments/<env>/app.rb` appends to the end.
- The project's ones run after the global plugins and before routing, so they also apply to
  `404` and `405`. The endpoint's ones run after `:auth` and `:rate_limit`, and see
  `env["boto.path_params"]` and `env["boto.principal"]`.
- Options go into the private `configure`, validated at boot. `request(env)`
  returns a `Rack::Request` over the `env`.
- `call_next(env)` always returns the triple, even when something further in fails: a
  `not_found`, a `422` from the schema, a `Boto::Error` raised by
  another middleware or plugin, or an unexpected error (`500`, logged once) arrive
  already as a response. The same goes for the plugins' `app.call(env)`,
  so `:cors` puts the headers on the error responses too.
- Without `call_next`, the request stops there: return your own triple or raise a
  `Boto::Error`, which becomes a JSON response like in any endpoint.
- The same instance serves every request: do not keep request state in
  instance variables.
- The files in `src/middlewares/` load under `Pedidos::Middlewares` (0.29).
  References to the old name (`Pedidos::RequestId`) work with a warning until
  1.0, but the class in the file must have the new name; otherwise the boot fails and
  says how to fix it. `boto check` points out the files before you update.
</content>
