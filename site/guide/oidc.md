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

And the callback. When the login fails, the provider sends `error` instead of `code`, so both are optional here:

```ruby
class Painel::Sessions::Callback < Boto::Endpoint
  get "/login/:provider/callback"
  skip :auth
  param :provider, String
  param :code, String, required: false
  param :state, String
  param :iss, String, required: false
  param :error, String, required: false
  redirects

  def call(provider:, state:, code: nil, iss: nil, error: nil)
    identity = oidc.complete(provider, code:, state:, iss:, error:)
    # Link the account by identity.issuer and identity.subject: an e-mail can change or be unverified.
    oidc.sign_in(email: identity.email, name: identity.name)
    redirect_to identity.return_to
  rescue Boto::Oidc::InteractionRequired => e
    # The silent login (prompt=none) failed: the interactive one takes over.
    redirect_to oidc.authorization_url(provider, return_to: e.return_to)
  end
end
```
{: data-file="apps/painel/src/endpoints/sessions/callback.rb" }

- `oidc.authorization_url` builds the provider's URL with the PKCE challenge, the `state` and the `nonce`. It keeps the pending login in the session, under a key of its own for each provider.
- `oidc.complete` checks the callback: the `state` (single use), then the provider's `error`, the code exchange and the `id_token` (the list of checks is in "What the Boto checks in the id_token", below). It returns a `Boto::OAuth2::Identity`, with `provider`, `issuer`, `subject`, `email`, `email_verified`, `name`, `roles`, `claims`, `return_to` and the authentication context: `acr`, `amr` (an Array) and `auth_time` (a UTC `Time`), `nil` when the provider does not send them. Its `tokens` are filled only with `keep_tokens`.
- `oidc.sign_in` runs after `complete`, in the same request, and writes the login. The session gets a new id on each sign-in (`rotate_session: true`, the default).
- A `return_to` that is not a path of this site is replaced by `/`.
- The link to start a login is a plain `<a href="/login/corp">`, which is also the form that [boto-rb-web](#with-boto-rb-web) needs.

## Parameters per request

`oidc.authorization_url` takes the parameters of one request after `return_to:`. They go in the provider's URL, and they win over the provider's `params:`:

```ruby
class Painel::Sessions::Start < Boto::Endpoint
  get "/login/:provider"
  skip :auth
  param :provider, String
  param :return_to, String, required: false
  param :login_hint, String, required: false
  redirects

  def call(provider:, return_to: "/", login_hint: nil)
    redirect_to oidc.authorization_url(provider, return_to:, login_hint:, prompt: "select_account")
  end
end
```
{: data-file="apps/painel/src/endpoints/sessions/start.rb" }

- `scopes:` replaces the provider's `scopes` for this request. `openid` is always requested.
- `prompt:` takes `none`, `login`, `consent` or `select_account`, as a String or an Array. `none` cannot come with another value.
- `max_age:` (in seconds), `login_hint:`, `acr_values:`, `ui_locales:`, `claims_locales:` and `display:` (`page`, `popup`, `touch` or `wap`) go to the URL under the names of OpenID Connect. The lists (`acr_values:`, `ui_locales:`, `claims_locales:`) take an Array, joined with spaces.
- `id_token_hint:` takes the `id_token` as a String, or `:session` for the `id_token` kept in the session. `:session` needs `keep_tokens: true`; without it the call raises `ArgumentError`.
- `claims:` sends the `claims` parameter for this request only, as in [the claims section](#the-claims-parameter).
- A key that the method does not know, and a `prompt` that breaks the rules above, raise `ArgumentError`.
- `offline_access` in `scopes`, from the provider or from the request, adds `prompt=consent` when the request has no `prompt` (OpenID Connect Core 11).

What the request asks for stays in the login state, next to `state` and `nonce`, and the callback checks it: `max_age` needs an `auth_time`, and `acr_values` needs an `acr` among the values asked.

## Step-up with acr and max_age

A sensitive action can ask for a new login with a second factor. `max_age:` says how old the login may be, in seconds, and `acr_values:` names the authentication context that the provider must have used:

```ruby
redirect_to oidc.authorization_url(:corp, return_to: "/pagamentos", max_age: 300,
                                          acr_values: %w[urn:loja:mfa], prompt: "login")
```
{: data-file="apps/painel/src/endpoints/payments/confirm.rb" }

- The callback refuses the login when `max_age` is asked and the `id_token` has no `auth_time`, or when the login is older than `max_age`. It also refuses when `acr_values` is asked and the `acr` is missing or is not one of the values. Each refusal is a `LoginError`, which answers `401`.
- The `max_age` of the request replaces the provider's `max_age` for this check.
- `acr`, `amr` and `auth_time` of the login are in `Boto::OAuth2::Identity`. The project keeps what it needs with `oidc.sign_in` and checks it where the action runs, for example in an `authorize` block.

## Silent login with prompt=none

`prompt: "none"` asks the provider to log the user in without showing any screen. When the user must interact, the provider does not show its login page: it sends the callback an `error` instead, with the code `login_required`, `interaction_required`, `consent_required` or `account_selection_required`. The silent login is the same request, with `prompt` alone:

```ruby
redirect_to oidc.authorization_url(provider, return_to: "/", prompt: "none")
```

The callback in [Log users in](#log-users-in) handles the failure. Its `rescue` sends the user to the interactive login, which has no `prompt=none`, so the callback cannot loop.

- The `state` is still checked before the `error`: a `state` that does not match is a `LoginError` ("state does not match"), not the provider's error.
- `Boto::Oidc::InteractionRequired` is raised for those four codes. It is a `Boto::OAuth2::ProviderError`, which is a `LoginError`, and it carries the `code` and the `return_to` of the flow, already checked (a path of this site).
- Without the `rescue`, it answers `401` like any `LoginError`.
- A callback generated before this version declares `code` as required, so a provider's error answers `422` before `oidc.complete`. Change its `code` to `required: false`, add `param :error, String, required: false` and the `rescue` above.

## The claims parameter

The `claims` parameter of OpenID Connect (Core 5.5) asks the provider for claims beyond the scopes. The provider's `claims_request:` option sends it with every request. `claims:` on a request replaces it for that request, and `claims: nil` turns it off there:

```ruby
plugin.use :oidc, providers: {
  corp: {
    issuer: "https://sso.loja.com/realms/corp",
    claims_request: {
      id_token: { acr: { essential: true, values: %w[urn:loja:mfa] }, auth_time: { essential: true } },
      userinfo: { email: { essential: true }, phone_number: nil }
    },
    # ...
  }
}

oidc.authorization_url(:corp, return_to:, claims: { id_token: { acr: { essential: true, value: "urn:loja:mfa" } } })
```
{: data-file="apps/painel/config/plugins.rb" }

- The option has its own name because the provider's `claims` option already maps the fields of `Identity`.
- The boot checks the format: only `id_token` and `userinfo`, and each claim is `nil` or a Hash with `essential`, `value` or `values`.
- The callback checks only what the Core asks a Relying Party to check: an essential `acr` (with its `value` or `values`) and an essential `auth_time`. The other claims may be missing, because the provider decides what it sends (5.5.1).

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

The logout changes state, so it is a `POST`, and `:csrf` checks it. A `GET` would let any link log the user out, and an HTML form does not send `DELETE`. The generated endpoint is:

```ruby
class Painel::Sessions::Destroy < Boto::Endpoint
  # POST because an HTML form sends POST, not DELETE; the :csrf plugin checks it.
  post "/logout"
  redirects

  # Without a login the principal is nil: the session is cleared and nothing goes to the provider.
  def call = redirect_to oidc.sign_out(provider: principal&.fetch(:provider, nil), return_to: "/")
end
```
{: data-file="apps/painel/src/endpoints/sessions/destroy.rb" }

- `oidc.sign_out(return_to:)` clears the whole session and returns the local `return_to`.
- With `provider:`, when the discovery announces an `end_session_endpoint`, it returns that URL with the `client_id`, a `post_logout_redirect_uri` and, when the `id_token` was kept, an `id_token_hint`. The `post_logout_redirect_uri` is the origin of `redirect_uri` plus `return_to`, unless you set `post_logout_redirect_uri:`, and the provider must accept it. Without an `end_session_endpoint`, the logout is local.
- An OAuth 2.0 provider has no end session, so its logout is local.
- With `keep_tokens: true` and a `revocation_endpoint` in the discovery, `oidc.sign_out` first revokes the kept `refresh_token` there (RFC 7009), while the session still has it. A failed revocation is logged by its error class, and the logout goes on.
- `redirect_to` accepts that external URL, so the browser goes to the provider and comes back to `return_to`.
- The page's `form-action 'self'` also checks the redirect that answers a form, so a logout `<form>` that requests HTML gets an exit page instead: a `200` with a `meta refresh` and a link to the provider's URL, which the policy does not block (see [Redirect]({{ '/guide/endpoints/' | relative_url }}#redirect)).

## With boto-rb-web

- The sign-in button is a link, never a `<form>`: the page's `form-action 'self'` blocks the redirect to the provider. `boto check` warns about a form that starts a login.
- The view has no session and no `principal`. The endpoint of the page puts what the page shows in `returns`. A component in the layout reads the user with `source` from an endpoint that returns `principal.slice(:name, :email)`.
- Actions and SSE go through the stack of the mirrored endpoint, so `:oidc` applies to them. A session that expired in an action answers `401` with `X-Boto-Login`, and the web runtime navigates to the login with the page's `return_to`.
- A session that lost its CSRF token (it expired, or the logout in another tab cleared it) refuses the action with `403` and `x-boto-csrf: session`. The web runtime reloads the page, so the `GET` goes through the login; a page loaded 10 s ago or less does not reload, because it got a token at load and a browser that drops the session cookie would loop.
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
- The keys come from the discovery document's JWKS, read when the provider loads and chosen by the token's `kid`. A request makes no HTTP call, except one JWKS refresh for an unknown `kid`, at most once per `jwks_refresh_interval` (60 s). The read at load does not count, so a key the provider rotates right after the boot is found at once.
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
| `claims_request` | `nil` | the `claims` parameter that goes with every request (see [the claims section](#the-claims-parameter)) |
| `trusted_audiences` | `[]` | extra audiences that the `id_token` may have, besides the `client_id` |
| `token_auth` | from the discovery | how the client authenticates at the token endpoint; `:client_secret_jwt` is also accepted |
| `algorithms` | from the discovery, asymmetric only | the algorithms of the `id_token`; `HS256`, `HS384` and `HS512` only with a `client_secret` of enough size |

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

## Trusted audiences

The `aud` of an `id_token` can name more than one audience. The Boto accepts the `client_id` and the extra audiences listed in `trusted_audiences` (empty by default). An `id_token` with any other extra audience is refused:

```ruby
corp: {
  issuer: "https://sso.loja.com/realms/corp",
  trusted_audiences: %w[pedidos-api],
  # ...
}
```

- OpenID Connect Core (3.1.3.7, step 3) asks the Relying Party to refuse an audience it does not trust. So an `id_token` issued for several APIs needs each of them in `trusted_audiences`.
- With more than one audience, `azp` must be present and equal to the `client_id`.

## HS256 with the client_secret

Some providers sign the `id_token` with HMAC, using the `client_secret` as the key. Declare the algorithm in `algorithms`, next to the secret:

```ruby
corp: {
  issuer: "https://sso.loja.com/realms/corp",
  algorithms: %w[HS256],
  client_secret: -> { plugin.credentials.fetch(:corp, :client_secret) },
  # ...
}
```
{: data-file="apps/painel/config/plugins.rb" }

- `HS*` is accepted only when `algorithms` lists it. The discovery never turns it on by itself: the default is asymmetric algorithms only.
- The key is the `client_secret`, as UTF-8 bytes. A `kid` or an `oct` key of the JWKS is never the key, so a public key cannot be used as an HMAC key.
- The boot refuses `HS*` without a `client_secret`, and with one shorter than the hash needs: 32 bytes for `HS256`, 48 for `HS384` and 64 for `HS512`.
- The boot warns, and `boto check` lists the provider. Whoever holds the `client_secret` (the provider and the project itself) can forge an `id_token`, so use `HS*` only when the provider signs with the secret.
- The `:oidc` strategy of a Resource Server still refuses `HS*`: it checks the provider's bearer tokens with the public keys only.

## client_secret_jwt

Some providers ask the client to authenticate at the token endpoint with a JWT signed by the `client_secret`, instead of sending the secret (OpenID Connect Core 9). Set it with `token_auth:`:

```ruby
corp: {
  issuer: "https://sso.loja.com/realms/corp",
  token_auth: :client_secret_jwt,
  client_secret: -> { plugin.credentials.fetch(:corp, :client_secret) },
  # ...
}
```

- The assertion is signed with HS256 and the `client_secret`. It has a random `jti`, it lives 60 seconds and its `aud` is the token endpoint.
- The `client_secret` needs at least 32 bytes; a shorter one is refused.
- The same option works in `:oauth2_clients`.

## UserInfo as a JWT

Some providers answer the UserInfo request with a signed JWT (`application/jwt`) instead of JSON. The gem verifies it as a JWS, with the provider's keys (or `HS*` with the `client_secret`, when `algorithms` lists it), and checks:

- `iss` equals the issuer, when the JWT has one;
- `aud` contains the `client_id`, when the JWT has one;
- `sub` equals the `sub` of the `id_token`, as it does with JSON.

An encrypted JWT is refused, because the gem does not decrypt it. The claims of the `id_token` still win over the UserInfo's in the merge.

## Refresh

`oidc.refresh(provider)` gets a new `id_token` with the refresh token. The gem checks it against the login's before it replaces the one kept in the session:

- the signature, `exp` and `iat`, as in a login;
- `iss`, `sub`, `aud` and `azp` equal to the login's;
- `auth_time` equal, when the login had one;
- `nonce` equal to the login's, when the new `id_token` has one.

When a check fails, the gem raises `Boto::Oidc::RefreshError` and the session does not change. An `id_token` of another user (another `sub`) is refused the same way.

## What the Boto checks in the id_token

The checks follow the order of the list in OpenID Connect Core 3.1.3.7. Each step is a method of its own, with a test in the gem.

| Step (Core 3.1.3.7) | What the Boto checks |
|---|---|
| 1 | The token is not encrypted: a JWE, with five parts, is refused. |
| 2 | `iss` equals the issuer, or the `issuer_template` filled from `tid`. |
| 3 | `aud` contains the `client_id`, and each other audience is in `trusted_audiences`. |
| 4 and 5 | `azp` is present with more than one audience, and equals the `client_id` when present. |
| 6 and 7 | `alg` is in `algorithms`, or announced by the discovery; `none` is refused. |
| 8 | `HS*`: the key is the `client_secret`, never a key of the JWKS. |
| 9 | `exp` is in the future, with `leeway`. |
| 10 | `iat` is present and not in the future. |
| 11 | `nonce` equals the one sent. |
| 12 | `acr` is present and is one of `acr_values` when the request asks for them, or when the `claims` asks for an essential `acr`. |
| 13 | `auth_time` is present when `max_age` (of the provider or of the request) or an essential `auth_time` asks for it, and the login is no older than `max_age`. |

The checks outside the list:

| Where | What the Boto checks |
|---|---|
| Core 2 | `sub` is a String of 1 to 255 ASCII characters. |
| Core 3.1.3.8 | `at_hash`, when present, is the left half of the hash of the access token, compared in constant time. |
| Core 10.1 | A token with no `kid` is accepted only when the JWKS has exactly one signing key for its `alg` (one RSA key for `RS*` and `PS*`, one key of the curve for `ES*`); otherwise it is refused, and it never makes the app read the JWKS. The same rule applies to the bearer tokens of the `:oidc` strategy. |
| Core 3.1.3.3 | The token response's `token_type` is `Bearer`, in any case. |

## Failed logins

`oidc.complete` raises `Boto::OAuth2::LoginError` when the callback fails the checks, including a code the provider refuses (reused, expired). It answers `401` with no detail: the reason stays in the error's message, for the log, and never reaches the response. The callback needs no `rescue`.

An error that the provider sends in the callback (`error`) raises `Boto::OAuth2::ProviderError`, also a `LoginError`, with the provider's `code`. `Boto::Oidc::InteractionRequired`, of the silent login, is a `ProviderError` too.

## Security

The boot refuses, with the option's name in the message:

- an unknown option, `response_type` (only the code flow exists), or a `params:` or `token_params:` that sets a protocol parameter;
- a provider without `client_id` or `redirect_uri`;
- `issuer_template` without a `discovery:` URL, and `discovery: false` without the endpoints;
- an endpoint that is not `https`, unless `allow_http` allows it (see below);
- `algorithms` with `none`, or an HS* algorithm without a `client_secret` of the size its hash needs;
- `client_secret_basic`, `client_secret_post` or `client_secret_jwt` without a `client_secret` (the last one with at least 32 bytes), and `private_key_jwt` without a `private_key`;
- a `claims_request` that does not match the format of the `claims` parameter;
- `:oidc` without `:sessions` declared before it, and a `login_path:` that is not a route with `skip :auth`.

Some choices work but weaken the login. The boot warns about each one, and `boto check` lists them, so a weaker setting is never silent:

- `pkce: :plain` or `pkce: false`;
- `nonce: false`, `check_azp: false` or `require_iss_param: false`;
- `allow_http: true` outside development and test;
- `response_mode: :form_post`;
- `keep_tokens: true`;
- `leeway` above 300 s, or `state_ttl` above 3600 s;
- `issuer_template` without `tenants:`;
- `algorithms` with an HS* algorithm, since whoever holds the `client_secret` can forge an `id_token`;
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
