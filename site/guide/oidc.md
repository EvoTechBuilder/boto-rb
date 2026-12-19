---
title: OpenID Connect and OAuth 2.0
parent: Guide
lang: en
permalink: /guide/oidc/
nav_order: 12.5
---

# OpenID Connect and OAuth 2.0

`boto-rb-oidc` logs users in with an OpenID Connect provider (Google, Microsoft Entra ID, Keycloak and others), checks the provider's access tokens in an API, and gets tokens for calls between services. A provider that speaks only OAuth 2.0, such as GitHub, gets a small profile class in the project. Both kinds run the same login: authorization code with PKCE, a `state` that is used once, and a `return_to` path.

The project keeps its rules. `sign_in` stores the data the project picks, and `authorize` decides what the user can do.

## Install

Declare the gem in the project's `Gemfile`, then run `boto bundle` in the solution:

```ruby
gem "boto-rb-oidc"
```
{: data-file="apps/painel/Gemfile" }

The gem brings `boto-rb-oauth2` with it.

## Log users in

The login is kept in the session, so declare `:sessions` before `:oidc`. Add `:csrf` for the logout and the forms of the project:

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :sessions
  plugin.use :csrf
  plugin.use :oidc, providers: {
    corp: {
      issuer: "https://sso.loja.com/realms/corp",
      client_id: plugin.env.fetch("CORP_CLIENT_ID"),
      client_secret: -> { plugin.credentials.fetch(:corp, :client_secret) },
      redirect_uri: "https://painel.loja.com/login/corp/callback"
    }
  }
end
```
{: data-file="apps/painel/config/plugins.rb" }

- Each provider is a name and a Hash of options. The endpoints, keys and algorithms come from the provider's discovery document, read once at start.
- `redirect_uri:` is required and is the full callback URL, registered at the provider. The gem does not build it from the request.
- A secret given as a lambda is read at start. A boot error names the option, never its value.

`boto g oidc-login` writes the endpoints of the login and the logout, each with its test. The argument is the project and the provider name, declared above:

```sh
boto g oidc-login painel corp
```

It writes `sessions/start.rb` and `sessions/callback.rb`, which start and finish the login, and `sessions/destroy.rb`, which logs out. The start is the one the generator writes:

```ruby
class Painel::Sessions::Start < Boto::Endpoint
  get "/login/:provider"
  skip :auth
  param :provider, String
  param :return_to, String, required: false
  redirects

  def call(provider:, return_to: "/") = redirect_to oidc.authorization_url(provider, return_to:)
end
```
{: data-file="apps/painel/src/endpoints/sessions/start.rb" }

And the callback:

```ruby
class Painel::Sessions::Callback < Boto::Endpoint
  get "/login/:provider/callback"
  skip :auth
  param :provider, String
  param :code, String
  param :state, String
  param :iss, String, required: false
  redirects

  def call(provider:, code:, state:, iss: nil)
    identity = oidc.complete(provider, code:, state:, iss:)
    # Link the account by identity.issuer and identity.subject: an e-mail can change or be unverified.
    oidc.sign_in(email: identity.email, name: identity.name)
    redirect_to identity.return_to
  end
end
```
{: data-file="apps/painel/src/endpoints/sessions/callback.rb" }

- `oidc.authorization_url` builds the provider's URL with the PKCE challenge, the `state` and the `nonce`. It keeps the pending login in the session, under a key of its own for each provider.
- `oidc.complete` checks the callback: the `state` (single use), the code exchange and the `id_token` (signature, issuer, audience, expiry, nonce). It returns a `Boto::OAuth2::Identity`, with `provider`, `issuer`, `subject`, `email`, `email_verified`, `name`, `roles`, `claims` and `return_to`. Its `tokens` are filled only with `keep_tokens`.
- `oidc.sign_in` runs after `complete`, in the same request, and writes the login. The session gets a new id on each sign-in (`rotate_session: true`, the default).
- A `return_to` that is not a path of this site is replaced by `/`.
- The link to start a login is a plain `<a href="/login/corp">`, which is also the form that [boto-rb-web](#with-boto-rb-web) needs.

## Who is logged in

The endpoints read the login through the `:auth` strategy `:oidc`, with `login_path:` pointing to the start route. Declare it after `:oidc`:

```ruby
plugin.use :auth, strategy: :oidc, login_path: "/login/corp"
```
{: data-file="apps/painel/config/plugins.rb" }

```ruby
class Painel::Me::Show < Boto::Endpoint
  get "/me"

  def call = principal.slice(:provider, :email, :name)
end
```
{: data-file="apps/painel/src/endpoints/me/show.rb" }

- `principal` is the hash that `oidc.sign_in` wrote, with symbol keys and frozen. It also has `provider`, `issuer` and `subject`. The provider's tokens never go into it.
- Without a session, a request that asks for HTML gets `303` to `login_path?return_to=<current path>`. The rest (JSON, view actions, SSE) get `401` with an `X-Boto-Login` header that names the login path, with the `SCRIPT_NAME` in front.
- The `401` also carries `WWW-Authenticate` only when bearer tokens are accepted too (see [Resource Server](#resource-server)).
- The `login_path` must be a `GET` route of an endpoint with `skip :auth`. The boot checks it.
- `authorize`, `skip :auth` and `authenticate :name` work as usual, because the login is one more strategy.

## Logout

The logout changes state, so it is a `DELETE` or a `POST`, and `:csrf` checks it. A `GET` would let any link log the user out. The generated endpoint is:

```ruby
class Painel::Sessions::Destroy < Boto::Endpoint
  delete "/logout"
  redirects

  # Without a login the principal is nil: the session is cleared and nothing goes to the provider.
  def call = redirect_to oidc.sign_out(provider: principal&.fetch(:provider, nil), return_to: "/")
end
```
{: data-file="apps/painel/src/endpoints/sessions/destroy.rb" }

- `oidc.sign_out(return_to:)` clears the whole session and returns the local `return_to`.
- With `provider:`, when the discovery announces an `end_session_endpoint`, it returns that URL with the `client_id`, a `post_logout_redirect_uri` and, when the `id_token` was kept, an `id_token_hint`. The `post_logout_redirect_uri` is the origin of `redirect_uri` plus `return_to`, unless you set `post_logout_redirect_uri:`, and the provider must accept it. Without an `end_session_endpoint`, the logout is local.
- An OAuth 2.0 provider has no end session, so its logout is local.
- `redirect_to` accepts that external URL, so the browser goes to the provider and comes back to `return_to`.

## With boto-rb-web

- The sign-in button is a link, never a `<form>`: the page's `form-action 'self'` blocks the redirect to the provider. `boto check` warns about a form that starts a login.
- The view has no session and no `principal`. The endpoint of the page puts what the page shows in `returns`. A component in the layout reads the user with `source` from an endpoint that returns `principal.slice(:name, :email)`.
- Actions and SSE go through the stack of the mirrored endpoint, so `:oidc` applies to them. A session that expired in an action answers `401` with `X-Boto-Login`, and the web runtime navigates to the login with the page's `return_to`.
- **Never put tokens in a view's `state`.** The snapshot is signed, not encrypted, so the browser can read it. Name and e-mail can go in a `state`. The provider's tokens (`keep_tokens`) never can. `boto check` warns about a `state` named after `access_token`, `refresh_token` or `id_token`.

## Resource Server

An API that receives the provider's access tokens uses the same `:oidc` strategy, with `issuer:` and `audience:`:

```ruby
plugin.use :auth, strategy: :oidc, issuer: "https://sso.loja.com/realms/corp",
                  audience: "pedidos", algorithms: %w[RS256 ES256]
```
{: data-file="apps/pedidos/config/plugins.rb" }

```ruby
class Pedidos::Orders::Index < Boto::Endpoint
  get "/orders"
  authorize { |principal| principal[:scope].to_s.split.include?("orders:read") }

  def call = { subject: principal[:sub] }
end
```
{: data-file="apps/pedidos/src/endpoints/orders/index.rb" }

- `issuer:` (or `issuer_template:` with `discovery:`) and `audience:` are required. A token issued for another API does not get in.
- The keys come from the discovery document's JWKS, chosen by the token's `kid`. A request makes no HTTP call, except one JWKS refresh for an unknown `kid`, at most once per `jwks_refresh_interval` (60 s).
- `algorithms` accepts only asymmetric algorithms: RS, PS, ES and EdDSA. The default is `RS256`. `none` and the HS* algorithms are refused.
- `scopes:` lists the scopes the token must carry, in `scope` or `scp`. A token without them gets `401`.
- The principal is the verified claims, with symbol keys. A subclass of the strategy can change it with `authenticate`.
- A second strategy, with a name, goes in `strategies:` of the `:auth`, and the endpoint borrows it with `authenticate :staff`, as in [Authentication]({{ '/guide/authentication/' | relative_url }}).
- The OpenAPI document lists an `openIdConnect` security scheme with the discovery URL, so the Swagger UI can read the provider's configuration.

## Client credentials

To call another API with the provider's client credentials, use `:oauth2_clients`. It is not a login: the project gets a token and sends it:

```ruby
plugin.use :oauth2_clients, clients: {
  estoque: {
    issuer: "https://sso.loja.com/realms/corp",
    client_id: plugin.env.fetch("ESTOQUE_CLIENT_ID"),
    client_secret: -> { plugin.credentials.fetch(:estoque, :client_secret) },
    scopes: %w[estoque:read]
  }
}
```
{: data-file="apps/pedidos/config/plugins.rb" }

```ruby
class Pedidos::Orders::Reserve < Boto::Operation
  def call(order)
    token = oauth2_token(:estoque)
    # Send the token as Authorization: Bearer in the call to the stock API.
  end
end
```
{: data-file="apps/pedidos/src/operations/orders/reserve.rb" }

- `oauth2_token(name)` works in endpoints, operations and middlewares. The token is cached and renewed 60 s before it expires (`refresh_before`), with one renewal at a time per process.
- `issuer:` takes the token endpoint from the discovery and needs `boto-rb-oidc`. `token_url:` declares it by hand, with only `boto-rb-oauth2`.
- Each client is built at start, in each worker, so its secret is read there.

## Providers and recipes

The options that matter most are below. The full list, with the rules and defaults, is in [the plugins reference]({{ '/reference/plugins/' | relative_url }}).

| Option | Default | What it does |
|---|---|---|
| `issuer` | required, or `issuer_template` | the issuer; the callback's `iss` must match it |
| `issuer_template` | `nil` | an issuer with `{tenantid}`, filled from the `tid` claim; needs `discovery:` |
| `tenants` | `nil` | the accepted `tid` values, or `:any`; `nil` accepts every tenant |
| `discovery` | from the issuer | the discovery URL, or `false` (then the endpoints are given by hand) |
| `client_id`, `redirect_uri` | required | the app's registration at the provider |
| `client_secret` | `nil` | a string or a lambda |
| `scopes` | `%w[openid email profile]` | `openid` is always requested |
| `params` | `{}` | extra parameters of the authorization URL; the flow's own are refused |
| `response_mode` | `:query` | `:query`, or `:form_post` (the callback is a `POST`) |
| `claims` | the OIDC claims | the claim (or path of claims) of `email`, `name`, `email_verified`, `subject` and `roles` |
| `require_claims` | `{}` | values the `id_token` must carry, one value or a list |
| `keep_tokens` | `false` | keeps the tokens in the session (see the warning below) |

`roles` has no standard claim, so it stays unmapped until the project names one.

`keep_tokens: true` puts the provider's `access_token`, `refresh_token` and `id_token` in the session cookie, and the cookie is limited to 4096 bytes. A provider with big tokens, such as a default Keycloak (about 4.2 KB of tokens), makes the cookie too large: the login does not finish and the write raises an error. Do not use `keep_tokens` with providers that send big tokens. It is also what `oidc.refresh` needs, and the boot warns about it.

{: .warning }

### Google

```ruby
google: {
  issuer: "https://accounts.google.com",
  client_id: plugin.env.fetch("GOOGLE_CLIENT_ID"),
  client_secret: -> { plugin.credentials.fetch(:google, :client_secret) },
  redirect_uri: "https://painel.loja.com/login/google/callback",
  params: { hd: "loja.com" },
  require_claims: { hd: "loja.com" }
}
```

`params:` suggests the company domain in the account picker. `require_claims:` is the check: an `id_token` without `hd: "loja.com"` fails the login.

### Microsoft Entra ID (multi-tenant)

```ruby
microsoft: {
  issuer_template: "https://login.microsoftonline.com/{tenantid}/v2.0",
  discovery: "https://login.microsoftonline.com/organizations/v2.0",
  tenants: %w[00000000-0000-0000-0000-000000000000],
  claims: { email: :preferred_username },
  client_id: plugin.env.fetch("ENTRA_CLIENT_ID"),
  client_secret: -> { plugin.credentials.fetch(:microsoft, :client_secret) },
  redirect_uri: "https://painel.loja.com/login/microsoft/callback"
}
```

The issuer depends on the tenant, so the gem replaces `{tenantid}` with the `tid` claim of the token before it compares the `iss`. The template needs `discovery:`. `tenants:` lists the directories that may log in; without it, every Entra tenant gets in, and the boot warns. `claims:` takes the e-mail from `preferred_username`, because not every token carries `email`.

### Keycloak

```ruby
corp: {
  issuer: "https://sso.loja.com/realms/corp",
  claims: { roles: [:realm_access, :roles] },
  client_id: plugin.env.fetch("CORP_CLIENT_ID"),
  client_secret: -> { plugin.credentials.fetch(:corp, :client_secret) },
  redirect_uri: "https://painel.loja.com/login/corp/callback"
}
```

The realm roles are a path of claims, `realm_access` then `roles`. Keycloak announces its `end_session_endpoint`, so `oidc.sign_out(provider: :corp)` also ends the session at Keycloak. The realm must accept the callback URL and the post-logout URL.

### GitHub (OAuth 2.0 only)

GitHub has no OpenID Connect. The `oauth2:` option declares its URLs, and a profile class turns the access token into the identity:

```ruby
github: {
  oauth2: {
    authorize_url: "https://github.com/login/oauth/authorize",
    token_url: "https://github.com/login/oauth/access_token",
    profile: Painel::Oauth::GithubProfile
  },
  client_id: plugin.env.fetch("GITHUB_CLIENT_ID"),
  client_secret: -> { plugin.credentials.fetch(:github, :client_secret) },
  redirect_uri: "https://painel.loja.com/login/github/callback",
  scopes: %w[read:user user:email]
}
```
{: data-file="apps/painel/config/plugins.rb" }

```ruby
class Painel::Oauth::GithubProfile < Boto::OAuth2::Profile
  issuer "https://github.com"
  hosts "api.github.com"

  def call(token)
    user = get("https://api.github.com/user", token)
    email = get("https://api.github.com/user/emails", token).find { _1["primary"] && _1["verified"] }
    { subject: user["id"], name: user["name"] || user["login"], email: email&.fetch("email"),
      email_verified: !email.nil?, claims: user }
  end
end
```
{: data-file="apps/painel/src/oauth/github_profile.rb" }

- `get` reaches only the declared `hosts`, through the gem's HTTP client, and returns the decoded JSON. An error status raises without the body, which could echo the token.
- `subject` must be stable: the numeric `id`, not the `login`, which the user can change. A profile that returns no subject raises.
- There is no `id_token`, no `nonce` and no end session. `oidc.sign_out(provider: :github)` only clears the session, and `keep_tokens` and `oidc.refresh` do not apply to OAuth 2.0 providers.

### Apple (`form_post`)

Apple returns the callback with a `POST` and a form body, so the login needs three changes:

```ruby
plugin.use :sessions, same_site: :none
plugin.use :oidc, providers: {
  apple: {
    issuer: "https://appleid.apple.com",
    client_id: plugin.env.fetch("APPLE_CLIENT_ID"),
    client_secret: -> { apple_client_secret },
    redirect_uri: "https://painel.loja.com/login/apple/callback",
    response_mode: :form_post,
    scopes: %w[name email]
  }
}
```
{: data-file="apps/painel/config/plugins.rb" }

- `same_site: :none` is needed because the `POST` comes from Apple's site, and a browser does not send a `SameSite=Lax` cookie on a cross-site `POST`. Without it the `state` of the login is not found. `:none` requires `secure: true`, which is the default outside development.
- The `client_secret` lambda returns the JWT that Apple asks for, signed by the project with its Apple key. The gem does not sign it.
- The callback is a `POST` that skips `:csrf`, because the request comes from Apple. The `state` is the check on it.

```ruby
class Painel::Sessions::AppleCallback < Boto::Schema
  field :code, String
  field :state, String
  field :iss, String, required: false
end

class Painel::Sessions::Callback < Boto::Endpoint
  post "/login/:provider/callback"
  skip :csrf
  param :provider, String
  body Painel::Sessions::AppleCallback, form: true
  redirects

  def call(provider:, body:)
    identity = oidc.complete(provider, code: body.code, state: body.state, iss: body.iss)
    oidc.sign_in(email: identity.email, name: identity.name)
    redirect_to identity.return_to, status: 303
  end
end
```
{: data-file="apps/painel/src/endpoints/sessions/callback.rb" }

The boot warns about `response_mode: :form_post`, because the state is the only check on that callback.

## Failed logins

`oidc.complete` raises `Boto::OAuth2::LoginError` when the callback fails the checks, including a code the provider refuses (reused, expired). It answers `401` with no detail: the reason stays in the error's message, for the log, and never reaches the response. The callback needs no `rescue`.

## Security

The boot refuses, with the option's name in the message:

- an unknown option, `response_type` (only the code flow exists), or a `params:` or `token_params:` that sets a protocol parameter;
- a provider without `client_id` or `redirect_uri`;
- `issuer_template` without a `discovery:` URL, and `discovery: false` without the endpoints;
- an endpoint that is not `https`, unless `allow_http` allows it (see below);
- `algorithms` with `none` or an HS* algorithm;
- `client_secret_basic` or `client_secret_post` without a `client_secret`, and `private_key_jwt` without a `private_key`;
- `:oidc` without `:sessions` declared before it, and a `login_path:` that is not a route with `skip :auth`.

Some choices work but weaken the login. The boot warns about each one, and `boto check` lists them, so a weaker setting is never silent:

- `pkce: :plain` or `pkce: false`;
- `nonce: false`, `check_azp: false` or `require_iss_param: false`;
- `allow_http: true` outside development and test;
- `response_mode: :form_post`;
- `keep_tokens: true`;
- `leeway` above 300 s, or `state_ttl` above 3600 s;
- `issuer_template` without `tenants:`;
- `rotate_session: false`, which keeps the session and so allows session fixation.

`allow_http` is `nil` by default. In development and test, `http` is allowed only for `localhost` and `127.0.0.1`. Everywhere else the URLs must be `https`.

Secrets are read once, at start. Messages name the option, never the value.

## Testing

The generated tests replace `oidc` with a stub, so they run without a provider. To run a real login without the network, the gem has two Rack fakes in `lib`:

```ruby
provider = Boto::Oidc::Testing::FakeProvider.new(client_id: "painel", client_secret: "secret",
                                                 redirect_uri: "https://painel.test/login/corp/callback")
```

- `Boto::Oidc::Testing::FakeProvider` is an OpenID provider: discovery, JWKS, the token endpoint with an `id_token`, and `/userinfo`. `next_id_token` makes the next `id_token` wrong, to test the rejection.
- `Boto::OAuth2::Testing::FakeServer` is an OAuth 2.0 server with the same kind of parameters. `serve_api(path, body)` answers `GET` for a path with a token the server issued, and `fail_next(endpoint, error)` makes the next call fail.

The `client_factory:` option of `plugin.use :oidc` routes the project's HTTP calls to these fakes. The complete wiring is in `gems/boto-rb-oidc/test/support/oidc_app_fixtures.rb`.

The Keycloak integration test (`gems/boto-rb-oidc/test/integration/keycloak_test.rb`) runs the login, the bearer token, the client credentials and the logout against a real Keycloak. It is skipped unless `BOTO_TEST_KEYCLOAK_URL` points to one; the CI starts it with the realm in `test/integration/realm.json`.
