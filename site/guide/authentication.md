---
title: Authentication
parent: Guide
lang: en
permalink: /guide/authentication/
nav_order: 12
---

# Authentication

`:auth` does not log users in for you: it hands over the parts, and the code for who
the user is, where they live and what they can do stays in the project.

**Project strategy.** Each scheme is a class in `Boto::Authentication`
(`Bearer`, `Basic`, `ApiKey`, `Jwt` and `Signature`). The scheme reads the header,
validates the format and the signature and compares in constant time. The project inherits
from the scheme and writes only the rule, in `authenticate`, which already receives the
extracted data. The return value becomes the endpoint's `principal`, and `nil` responds `401`.

```ruby
class Pedidos::Middlewares::Auth::UserToken < Boto::Authentication::Jwt
  # The Jwt already checked signature, exp, iss and aud.
  def authenticate(claims)
    Pedidos::UserRepository.find(claims["sub"])   # deleted user: nil, 401
  end
end
```
{: data-file="apps/pedidos/src/middlewares/auth/user_token.rb" }

```ruby
plugin.use :auth, strategy: Pedidos::Middlewares::Auth::UserToken,
                  algorithms: %w[HS256], secret: -> { plugin.env.fetch("JWT_SECRET") }
```
{: data-file="apps/pedidos/config/plugins.rb" }

The `:jwt` secret needs a minimum size: 32 bytes for `HS256`, 48 for `HS384` and 64 for `HS512`, and the boot refuses a shorter one. Set `issuer:` and `audience:` as well: without `audience:`, a token issued for another service, signed with the same key, passes, and `boto check` warns when either one is missing.

A secret given as a lambda (`secret:`, `public_key:`, `tokens:`, `credentials:`, `keys:`) is read once, when the app starts: a missing variable stops the boot with `plugin :auth failed to start`. Commands that only read the API contract (`boto openapi`, `boto client`, `boto check`) do not start the plugins, so they run without the secret. A value given directly, without a lambda, is checked when the plugin is configured.

| Scheme | `authenticate` receives | Without overriding |
|---|---|---|
| `Bearer` | the token | checks against `tokens:` |
| `Basic` | `username, password` | checks against `credentials:` |
| `ApiKey` | the key from the `header:` | checks against `keys:` |
| `Jwt` | the verified claims | returns the claims |
| `Signature` | the signed body | returns the default principal |

- `strategy: :jwt` is the shortcut for `Boto::Authentication::Jwt`. A subclass
  is referenced by its class name, also in the endpoint's `authenticate`.
- When you override `authenticate`, `tokens:`, `credentials:` and `keys:` are no longer
  required. Your own options go in the private `configure`, calling
  `super` with the scheme's ones.
- The recommended folder is `src/middlewares/auth/`. The strategy is not a
  `Boto::Middleware`: it does not go into `app.middleware`, only into `strategy:` and
  `authenticate`.
- The old names (`Boto::Plugins::Auth::Jwt` and the others) were removed in 1.0.

**Two authentications in one project.** When some endpoints take another
kind of client (partners with a key, administrators with a JWT), declare the
extra strategy by name in `strategies:` of the `:auth`, where the project env
exists, and borrow it in the endpoint with `authenticate`:

```ruby
plugin.use :auth, strategy: Scheduling::Middlewares::Auth::PartnerKey,
                  strategies: {
                    admin: { strategy: :jwt, algorithms: %w[HS256],
                             secret: -> { plugin.env.fetch("ADMIN_JWT_SECRET") } }
                  }
```
{: data-file="apps/scheduling/config/plugins.rb" }

```ruby
class Scheduling::Admin::Partners::Index < Boto::Endpoint
  get "/admin/partners"
  authenticate :admin

  def call = Scheduling::PartnerRepository.all
end
```
{: data-file="apps/scheduling/src/endpoints/admin/partners/index.rb" }

- The options stay in `config/plugins.rb`: `authenticate :admin, header: "X"`
  stops the boot, and so does a name that does not exist. A name equal to a
  built-in scheme (`:basic`, `:bearer`, `:api_key`, `:jwt`, `:signature`) is
  refused, because the endpoint would be ambiguous.
- Each named strategy is built once and reads its secrets when `:auth` starts,
  like the main one. `config/environments/<env>/plugins.rb` changes it like any
  other option.
- The login signs with it: `app.plugin(:auth).issue_token(claims, expires_in: 3600, strategy: :admin)`.
- OpenAPI documents it as a security scheme with its name (`admin`).

The [clinic-api example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/clinic-api) uses both: partners send an `X-API-Key`, and the admin routes take the `admin` JWT.

**Authorization.** `authorize` runs after `:auth`, with the principal and the
params the block asks for:

```ruby
class Pedidos::Orders::Destroy < Boto::Endpoint
  delete "/orders/:id"
  param :id, Integer
  authorize { |user, id:| user.admin? || user.owns_order?(id) }   # false: 403

  def call(id:) = Pedidos::OrderRepository.delete(id)
end
```

An `authorize` with `skip :auth`, without `:auth` in the project, or asking for a param that
does not exist makes the boot fail.

**Login.** The parts that are easy to get wrong come ready:

```ruby
class Pedidos::Sessions::Create < Boto::Endpoint
  post "/sessions"
  skip :auth
  rate_limit limit: 5, period: 60, key: :email
  body Pedidos::LoginSchema

  def call(body:)
    user = Pedidos::UserRepository.find_by(:email, body.email)
    unauthorized unless user && Boto::Security::Password.verify(body.password, user.password_hash)

    { token: app.plugin(:auth).issue_token({ sub: user.id }, expires_in: 3600) }
  end
end
```
{: data-file="apps/pedidos/src/endpoints/sessions/create.rb" }

- `Boto::Security::Password.hash(password)` and `.verify(password, hash)`: scrypt from
  OpenSSL, with a random salt and the costs stored in the hash. `verify` compares in
  constant time and returns `false` for an invalid hash. The hash costs ~50 ms
  of CPU, so use `rate_limit` on the login route.
- `app.plugin(:auth).issue_token(claims, expires_in:)` signs with the same `:jwt`
  that verifies the requests, and adds `iat`, `exp`, `iss` and `aud`. With another
  strategy, or with a `:jwt` that only has `public_key:`, it is an error.
  `Boto::Security::Token.issue(claims, expires_in:, algorithm:, secret:)` (or
  `private_key:`) works without the plugin.
- `Boto::Security::Token.random` generates an opaque token, for those who store
  sessions in the database.
- The endpoint's `rate_limit` uses the project's `:rate_limit` store (memory or
  Redis), counts before `authorize` and stores the key as a digest, without the email
  in plain text. The project's per-IP limit still applies before it.

For login with a provider (Google, Microsoft Entra ID, Keycloak) and bearer tokens of an OpenID Connect provider, see [OpenID Connect and OAuth 2.0]({{ '/guide/oidc/' | relative_url }}).
