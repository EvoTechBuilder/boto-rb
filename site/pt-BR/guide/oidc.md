---
title: OpenID Connect e OAuth 2.0
parent: Guia
lang: pt-BR
permalink: /guide/oidc/
nav_order: 12.5
---

# OpenID Connect e OAuth 2.0

`boto-rb-oidc` faz login de usuários com um provedor OpenID Connect (Google, Microsoft Entra ID, Keycloak e outros), valida os access tokens do provedor numa API e obtém tokens para chamadas entre serviços. Um provedor que fala só OAuth 2.0, como o GitHub, ganha uma pequena classe de profile no projeto. Os dois tipos usam o mesmo login: código de autorização com PKCE, um `state` de uso único e um caminho `return_to`.

O projeto mantém as suas regras. O `sign_in` grava os dados que o projeto escolhe, e o `authorize` decide o que o usuário pode fazer.

## Instalar

Declare a gem no `Gemfile` do projeto e rode `boto bundle` na solution:

```ruby
gem "boto-rb-oidc"
```
{: data-file="apps/painel/Gemfile" }

A gem traz a `boto-rb-oauth2` junto.

## Fazer login

O login fica na sessão, então declare `:sessions` antes de `:oidc`. Acrescente `:csrf` para o logout e os formulários do projeto:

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

- Cada provedor é um nome e um Hash de opções. Os endpoints, as chaves e os algoritmos vêm do documento de discovery do provedor, lido uma vez no start.
- `redirect_uri:` é obrigatório e é a URL completa do callback, cadastrada no provedor. A gem não a monta a partir da requisição.
- Um segredo dado como lambda é lido no start. O erro do boot cita a opção, nunca o valor.

O `boto g oidc-login` gera os endpoints do login e do logout, cada um com o seu teste. O argumento são o projeto e o nome do provedor, declarado acima:

```sh
boto g oidc-login painel corp
```

Ele escreve `sessions/start.rb` e `sessions/callback.rb`, que começam e terminam o login, e `sessions/destroy.rb`, que faz o logout. O início é o que o gerador escreve:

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

E o callback. Quando o login falha, o provedor manda `error` no lugar de `code`, então os dois são opcionais aqui:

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

- `oidc.authorization_url` monta a URL do provedor com o desafio do PKCE, o `state` e o `nonce`. Ele guarda o login pendente na sessão, numa chave própria de cada provedor.
- `oidc.complete` confere o callback: o `state` (uso único), depois o `error` do provedor, a troca do código e o `id_token` (a lista de conferências está em "O que o Boto confere no id_token", abaixo). Devolve um `Boto::OAuth2::Identity`, com `provider`, `issuer`, `subject`, `email`, `email_verified`, `name`, `roles`, `claims`, `return_to` e o contexto da autenticação: `acr`, `amr` (um Array) e `auth_time` (um `Time` em UTC), `nil` quando o provedor não manda. Os `tokens` só vêm preenchidos com `keep_tokens`.
- O `oidc.sign_in` roda depois do `complete`, na mesma requisição, e grava o login. A sessão ganha um id novo a cada login (`rotate_session: true`, o padrão).
- Um `return_to` que não é caminho deste site vira `/`.
- O link para começar um login é um `<a href="/login/corp">` simples, que é também a forma que a [boto-rb-web](#com-a-boto-rb-web) precisa.

## Parâmetros por pedido

`oidc.authorization_url` recebe os parâmetros de um pedido depois do `return_to:`. Eles vão na URL do provedor e vencem o `params:` do provedor:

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

- `scopes:` substitui os `scopes` do provedor neste pedido. O `openid` é sempre pedido.
- `prompt:` aceita `none`, `login`, `consent` ou `select_account`, como String ou Array. `none` não pode vir com outro valor.
- `max_age:` (em segundos), `login_hint:`, `acr_values:`, `ui_locales:`, `claims_locales:` e `display:` (`page`, `popup`, `touch` ou `wap`) vão para a URL com os nomes do OpenID Connect. As listas (`acr_values:`, `ui_locales:`, `claims_locales:`) recebem um Array, unido com espaços.
- `id_token_hint:` recebe o `id_token` como String, ou `:session` para o `id_token` guardado na sessão. `:session` exige `keep_tokens: true`; sem ele, a chamada levanta `ArgumentError`.
- `claims:` envia o parâmetro `claims` só neste pedido; veja a seção O parâmetro claims, abaixo.
- Uma chave que o método não conhece, e um `prompt` que quebra as regras acima, levantam `ArgumentError`.
- `offline_access` em `scopes`, do provedor ou do pedido, acrescenta `prompt=consent` quando o pedido não tem `prompt` (OpenID Connect Core 11).

O que o pedido exige fica no estado do login, ao lado do `state` e do `nonce`, e o callback confere: `max_age` exige um `auth_time`, e `acr_values` exige um `acr` entre os valores pedidos.

## Step-up com acr e max_age

Uma ação sensível pode pedir um login novo, com um segundo fator. `max_age:` diz quão velho o login pode ser, em segundos, e `acr_values:` nomeia o contexto de autenticação que o provedor precisa ter usado:

```ruby
redirect_to oidc.authorization_url(:corp, return_to: "/pagamentos", max_age: 300,
                                          acr_values: %w[urn:loja:mfa], prompt: "login")
```
{: data-file="apps/painel/src/endpoints/payments/confirm.rb" }

- O callback recusa o login quando `max_age` foi pedido e o `id_token` não tem `auth_time`, ou quando o login é mais velho que `max_age`. Também recusa quando `acr_values` foi pedido e o `acr` falta ou não está entre os valores. Cada recusa é um `LoginError`, que responde `401`.
- O `max_age` do pedido substitui o `max_age` do provedor nessa conferência.
- O `acr`, o `amr` e o `auth_time` do login ficam em `Boto::OAuth2::Identity`. O projeto guarda o que precisa com `oidc.sign_in` e confere onde a ação roda, por exemplo num bloco `authorize`.

## Login silencioso com prompt=none

`prompt: "none"` pede ao provedor que faça o login sem mostrar nenhuma tela. Quando o usuário precisa interagir, o provedor não mostra a página de login: ele manda ao callback um `error`, com o código `login_required`, `interaction_required`, `consent_required` ou `account_selection_required`. O login silencioso é o mesmo pedido, só com `prompt`:

```ruby
redirect_to oidc.authorization_url(provider, return_to: "/", prompt: "none")
```

O callback de "Fazer login" trata a falha. O `rescue` dele manda o usuário ao login interativo, que não tem `prompt=none`, então o callback não entra em laço.

- O `state` segue conferido antes do `error`: um `state` que não bate é um `LoginError` ("state does not match"), não o erro do provedor.
- `Boto::Oidc::InteractionRequired` é levantado para esses quatro códigos. Ele é um `Boto::OAuth2::ProviderError`, que é um `LoginError`, e leva o `code` e o `return_to` do fluxo, já conferido (um caminho deste site).
- Sem o `rescue`, ele responde `401` como qualquer `LoginError`.
- Um callback gerado antes desta versão declara `code` obrigatório, então um erro do provedor responde `422` antes do `oidc.complete`. Troque o `code` por `required: false`, acrescente `param :error, String, required: false` e o `rescue` acima.

## O parâmetro claims

O parâmetro `claims` do OpenID Connect (Core 5.5) pede ao provedor claims além dos escopos. A opção `claims_request:` do provedor o envia em todo pedido. `claims:` num pedido substitui essa opção só naquele pedido, e `claims: nil` a desliga ali:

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

- A opção tem nome próprio porque a opção `claims` do provedor já mapeia os campos do `Identity`.
- O boot confere o formato: só `id_token` e `userinfo`, e cada claim é `nil` ou um Hash com `essential`, `value` ou `values`.
- O callback confere só o que a Core pede que um Relying Party confira: um `acr` essencial (com o `value` ou os `values`) e um `auth_time` essencial. As outras claims podem faltar, porque o provedor decide o que manda (5.5.1).

## Quem está logado

Os endpoints leem o login pela estratégia `:oidc` do `:auth`, com `login_path:` apontando para a rota de início. Declare-a depois do `:oidc`:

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

- `principal` é o Hash que o `oidc.sign_in` gravou, com chaves Symbol e congelado. Ele traz também `provider`, `issuer` e `subject`. Os tokens do provedor nunca entram nele.
- Sem sessão, uma requisição que pede HTML recebe `303` para `login_path?return_to=<caminho atual>`. As demais (JSON, ações de view, SSE) recebem `401` com um header `X-Boto-Login` que leva o caminho do login, com o `SCRIPT_NAME` na frente.
- O `401` leva também `WWW-Authenticate` só quando tokens bearer também são aceitos (veja [Resource Server](#resource-server)).
- A `login_path` tem de ser uma rota `GET` de um endpoint com `skip :auth`. O boot confere.
- O `authorize`, o `skip :auth` e o `authenticate :nome` funcionam como sempre, porque o login é só mais uma estratégia.

## Logout

O logout altera estado, então é um `POST`, e o `:csrf` confere. Um `GET` deixaria qualquer link desconectar o usuário, e um formulário HTML não manda `DELETE`. O endpoint gerado é:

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

- `oidc.sign_out(return_to:)` limpa a sessão inteira e devolve o `return_to` local.
- Com `provider:`, quando o discovery anuncia um `end_session_endpoint`, ele devolve essa URL com o `client_id`, um `post_logout_redirect_uri` e, quando o `id_token` foi guardado, um `id_token_hint`. O `post_logout_redirect_uri` é a origem do `redirect_uri` mais o `return_to`, a menos que você defina `post_logout_redirect_uri:`, e o provedor tem de aceitá-lo. Sem `end_session_endpoint`, o logout é local.
- Um provedor OAuth 2.0 não tem fim de sessão, então o logout dele é local.
- Com `keep_tokens: true` e um `revocation_endpoint` no discovery, o `oidc.sign_out` revoga antes o `refresh_token` guardado lá (RFC 7009), enquanto a sessão ainda o tem. Uma revogação que falha é logada pela classe do erro, e o logout segue.
- O `redirect_to` aceita essa URL externa, então o navegador vai ao provedor e volta ao `return_to`.
- O `form-action 'self'` da página também confere o redirect que responde a um formulário, então um `<form>` de logout que pede HTML recebe uma página de saída no lugar dele: um `200` com um `meta refresh` e um link para a URL do provedor, que a política não bloqueia (veja [Redirect]({{ '/guide/endpoints/' | relative_url }}#redirect)).

## Com a boto-rb-web

- O botão de entrar é um link, nunca um `<form>`: o `form-action 'self'` da página bloqueia o redirect ao provedor. O `boto check` avisa sobre um formulário que inicia um login.
- A view não tem sessão nem `principal`. O endpoint da página põe no `returns` o que a página mostra. Um componente no layout lê o usuário com `source` de um endpoint que devolve `principal.slice(:name, :email)`.
- As ações e o SSE passam pela pilha do endpoint espelhado, então o `:oidc` vale para eles. Uma sessão expirada numa ação responde `401` com `X-Boto-Login`, e o runtime da web navega ao login com o `return_to` da página.
- Uma sessão que perdeu o token CSRF (expirou, ou o logout em outra aba a limpou) recusa a ação com `403` e `x-boto-csrf: session`. O runtime da web recarrega a página, então o `GET` passa pelo login; uma página carregada há 10 s ou menos não recarrega, porque recebeu um token ao carregar e um navegador que descarta o cookie da sessão entraria em laço.
- **Nunca ponha tokens no `state` de uma view.** O snapshot é assinado, não cifrado, então o navegador consegue lê-lo. Nome e e-mail podem ir para um `state`. Os tokens do provedor (`keep_tokens`) nunca. O `boto check` avisa sobre um `state` com nome de `access_token`, `refresh_token` ou `id_token`.

## Resource Server

Uma API que recebe access tokens do provedor usa a mesma estratégia `:oidc`, com `issuer:` e `audience:`:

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

- `issuer:` (ou `issuer_template:` com `discovery:`) e `audience:` são obrigatórios. Um token emitido para outra API não entra.
- As chaves vêm do JWKS do documento de discovery, lido quando o provedor carrega, e são escolhidas pelo `kid` do token. Uma requisição não faz chamada HTTP, exceto uma renovação do JWKS para um `kid` desconhecido, no máximo uma por `jwks_refresh_interval` (60 s). A leitura da carga não conta, então uma chave que o provedor troca logo depois do boot é achada na hora.
- `algorithms` aceita só algoritmos assimétricos: RS, PS, ES e EdDSA. O padrão é `RS256`. `none` e os HS* são recusados.
- `scopes:` lista os escopos que o token tem de trazer, em `scope` ou `scp`. Um token sem eles recebe `401`.
- O principal são as claims verificadas, com chaves Symbol. Uma subclasse da estratégia pode mudá-lo com `authenticate`.
- Uma segunda estratégia, com nome, vai em `strategies:` do `:auth`, e o endpoint a usa com `authenticate :staff`, como em [Autenticação]({{ '/guide/authentication/' | relative_url }}).
- O documento OpenAPI lista um esquema de segurança `openIdConnect` com a URL do discovery, para que o Swagger UI leia a configuração do provedor.

## Client credentials

Para chamar outra API com as credenciais de cliente do provedor, use `:oauth2_clients`. Não é login: o projeto obtém um token e o envia:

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

- `oauth2_token(nome)` funciona em endpoints, operations e middlewares. O token fica em cache e é renovado 60 s antes de expirar (`refresh_before`), com uma renovação por vez em cada processo.
- Com `issuer:`, o endpoint de token vem do discovery e precisa da `boto-rb-oidc`. Com `token_url:`, ele é declarado à mão, só com a `boto-rb-oauth2`.
- Cada cliente é montado no start, em cada worker, então o segredo é lido ali.

## Provedores e receitas

As opções mais importantes estão abaixo. A lista completa, com as regras e os padrões, está na [referência dos plugins]({{ '/reference/plugins/' | relative_url }}).

| Opção | Padrão | O que faz |
|---|---|---|
| `issuer` | obrigatório, ou `issuer_template` | o emissor; o `iss` do callback tem de ser igual a ele |
| `issuer_template` | `nil` | um emissor com `{tenantid}`, preenchido pela claim `tid`; precisa de `discovery:` |
| `tenants` | `nil` | os valores de `tid` aceitos, ou `:any`; `nil` aceita todo tenant |
| `discovery` | do emissor | a URL de discovery, ou `false` (então os endpoints são dados à mão) |
| `client_id`, `redirect_uri` | obrigatórios | o cadastro do app no provedor |
| `client_secret` | `nil` | uma string ou uma lambda |
| `scopes` | `%w[openid email profile]` | o `openid` é sempre pedido |
| `params` | `{}` | parâmetros extras da URL de autorização; os do próprio fluxo são recusados |
| `response_mode` | `:query` | `:query`, ou `:form_post` (o callback é um `POST`) |
| `claims` | as claims do OIDC | a claim (ou o caminho de claims) de `email`, `name`, `email_verified`, `subject` e `roles` |
| `require_claims` | `{}` | valores que o `id_token` tem de trazer, um valor ou uma lista |
| `keep_tokens` | `false` | guarda os tokens na sessão (veja o aviso abaixo) |
| `claims_request` | `nil` | o parâmetro `claims` que vai em todo pedido (veja O parâmetro claims) |
| `trusted_audiences` | `[]` | audiências extras que o `id_token` pode ter, além do `client_id` |
| `token_auth` | do discovery | como o cliente se autentica no endpoint de token; `:client_secret_jwt` também é aceito |
| `algorithms` | do discovery, só assimétricos | os algoritmos do `id_token`; `HS256`, `HS384` e `HS512` só com um `client_secret` do tamanho certo |

`roles` não tem claim padrão, então fica sem mapear até o projeto indicar uma.

`keep_tokens: true` põe o `access_token`, o `refresh_token` e o `id_token` do provedor no cookie de sessão, e o cookie é limitado a 4096 bytes. Um provedor com tokens grandes, como um Keycloak padrão (cerca de 4,2 KB de tokens), faz o cookie passar do limite: o login não termina e a gravação levanta um erro. Não use `keep_tokens` com provedores que mandam tokens grandes. É também o que o `oidc.refresh` precisa, e o boot avisa sobre isso.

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

O `params:` sugere o domínio da empresa no seletor de contas. O `require_claims:` é a conferência: um `id_token` sem `hd: "loja.com"` reprova o login.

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

O emissor depende do tenant, então a gem troca `{tenantid}` pela claim `tid` do token antes de comparar o `iss`. O template precisa de `discovery:`. O `tenants:` lista os diretórios que podem entrar; sem ele, qualquer tenant do Entra entra, e o boot avisa. O `claims:` tira o e-mail de `preferred_username`, porque nem todo token traz `email`.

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

Os papéis do realm são um caminho de claims, `realm_access` e depois `roles`. O Keycloak anuncia o `end_session_endpoint`, então `oidc.sign_out(provider: :corp)` encerra a sessão também no Keycloak. O realm tem de aceitar a URL do callback e a URL de pós-logout.

### GitHub (só OAuth 2.0)

O GitHub não tem OpenID Connect. A opção `oauth2:` declara as URLs dele, e uma classe de profile transforma o access token na identidade:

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

- O `get` alcança só os `hosts` declarados, pelo cliente HTTP da gem, e devolve o JSON decodificado. Um status de erro levanta sem o corpo, que poderia repetir o token.
- O `subject` tem de ser estável: o `id` numérico, não o `login`, que o usuário pode trocar. Um profile que não devolve subject levanta erro.
- Não há `id_token`, `nonce` nem fim de sessão. O `oidc.sign_out(provider: :github)` só limpa a sessão, e o `keep_tokens` e o `oidc.refresh` não se aplicam a provedores OAuth 2.0.

### Apple (`form_post`)

A Apple devolve o callback com um `POST` e um corpo de formulário, então o login precisa de três mudanças:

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

- O `same_site: :none` é preciso porque o `POST` vem do site da Apple, e o navegador não manda cookie `SameSite=Lax` num `POST` cross-site. Sem ele, o `state` do login não é encontrado. O `:none` exige `secure: true`, que é o padrão fora de development.
- A lambda do `client_secret` devolve o JWT que a Apple pede, assinado pelo projeto com a chave dele na Apple. A gem não o assina.
- O callback é um `POST` que pula o `:csrf`, porque a requisição vem da Apple. O `state` é a conferência dele.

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

O boot avisa sobre `response_mode: :form_post`, porque o `state` é a única conferência desse callback.

## Audiências confiáveis

O `aud` de um `id_token` pode nomear mais de uma audiência. O Boto aceita o `client_id` e as audiências extras listadas em `trusted_audiences` (vazio por padrão). Um `id_token` com qualquer outra audiência extra é recusado:

```ruby
corp: {
  issuer: "https://sso.loja.com/realms/corp",
  trusted_audiences: %w[pedidos-api],
  # ...
}
```

- A OpenID Connect Core (3.1.3.7, passo 3) pede ao Relying Party que recuse uma audiência em que ele não confia. Então um `id_token` emitido para várias APIs precisa de cada uma delas em `trusted_audiences`.
- Com mais de uma audiência, o `azp` tem de estar presente e ser igual ao `client_id`.

## HS256 com o client_secret

Alguns provedores assinam o `id_token` com HMAC, usando o `client_secret` como chave. Declare o algoritmo em `algorithms`, ao lado do segredo:

```ruby
corp: {
  issuer: "https://sso.loja.com/realms/corp",
  algorithms: %w[HS256],
  client_secret: -> { plugin.credentials.fetch(:corp, :client_secret) },
  # ...
}
```
{: data-file="apps/painel/config/plugins.rb" }

- `HS*` só é aceito quando `algorithms` o lista. O discovery nunca liga sozinho: o padrão são só algoritmos assimétricos.
- A chave é o `client_secret`, em bytes UTF-8. Uma chave `kid` ou `oct` do JWKS nunca é a chave, então uma chave pública não pode ser usada como chave HMAC.
- O boot recusa `HS*` sem `client_secret`, e com um segredo menor do que o hash exige: 32 bytes para `HS256`, 48 para `HS384` e 64 para `HS512`.
- O boot avisa, e o `boto check` lista o provedor. Quem tem o `client_secret` (o provedor e o próprio projeto) pode forjar um `id_token`, então use `HS*` só quando o provedor assina com o segredo.
- A estratégia `:oidc` de um Resource Server continua recusando `HS*`: ela confere os bearer tokens do provedor só com as chaves públicas.

## client_secret_jwt

Alguns provedores pedem que o cliente se autentique no endpoint de token com um JWT assinado pelo `client_secret`, em vez de mandar o segredo (OpenID Connect Core 9). Configure com `token_auth:`:

```ruby
corp: {
  issuer: "https://sso.loja.com/realms/corp",
  token_auth: :client_secret_jwt,
  client_secret: -> { plugin.credentials.fetch(:corp, :client_secret) },
  # ...
}
```

- A asserção é assinada com HS256 e o `client_secret`. Ela tem um `jti` aleatório, vale 60 segundos e o `aud` é o endpoint de token.
- O `client_secret` precisa de pelo menos 32 bytes; um menor é recusado.
- A mesma opção funciona em `:oauth2_clients`.

## UserInfo em JWT

Alguns provedores respondem o pedido de UserInfo com um JWT assinado (`application/jwt`), em vez de JSON. A gem confere como um JWS, com as chaves do provedor (ou `HS*` com o `client_secret`, quando `algorithms` o lista), e confere:

- `iss` igual ao emissor, quando o JWT tem `iss`;
- `aud` com o `client_id`, quando o JWT tem `aud`;
- `sub` igual ao `sub` do `id_token`, como já acontece com JSON.

Um JWT cifrado é recusado, porque a gem não decifra. As claims do `id_token` continuam vencendo as do UserInfo no merge.

## Refresh

`oidc.refresh(provider)` obtém um `id_token` novo com o refresh token. A gem confere esse token com o do login antes de substituir o que está guardado na sessão:

- a assinatura, `exp` e `iat`, como em um login;
- `iss`, `sub`, `aud` e `azp` iguais aos do login;
- `auth_time` igual, quando o login tinha;
- `nonce` igual ao do login, quando o `id_token` novo tem.

Quando uma conferência falha, a gem levanta `Boto::Oidc::RefreshError` e a sessão não muda. Um `id_token` de outro usuário (outro `sub`) é recusado do mesmo jeito.

## O que o Boto confere no id_token

As conferências seguem a ordem da lista da OpenID Connect Core 3.1.3.7. Cada passo é um método próprio, com um teste na gem.

| Passo (Core 3.1.3.7) | O que o Boto confere |
|---|---|
| 1 | O token não é cifrado: um JWE, com cinco partes, é recusado. |
| 2 | `iss` igual ao emissor, ou ao `issuer_template` preenchido com `tid`. |
| 3 | `aud` contém o `client_id`, e cada outra audiência está em `trusted_audiences`. |
| 4 e 5 | `azp` está presente com mais de uma audiência, e é igual ao `client_id` quando presente. |
| 6 e 7 | `alg` está em `algorithms`, ou anunciado pelo discovery; `none` é recusado. |
| 8 | `HS*`: a chave é o `client_secret`, nunca uma chave do JWKS. |
| 9 | `exp` está no futuro, com o `leeway`. |
| 10 | `iat` está presente e não está no futuro. |
| 11 | `nonce` é igual ao enviado. |
| 12 | `acr` está presente e é um dos `acr_values`, quando o pedido os pede, ou quando o `claims` pede um `acr` essencial. |
| 13 | `auth_time` está presente quando `max_age` (do provedor ou do pedido) ou um `auth_time` essencial o pede, e o login não é mais velho que `max_age`. |

As conferências fora da lista:

| Onde | O que o Boto confere |
|---|---|
| Core 2 | `sub` é uma String de 1 a 255 caracteres ASCII. |
| Core 3.1.3.8 | `at_hash`, quando presente, é a metade esquerda do hash do access token, comparada em tempo constante. |
| Core 10.1 | Um token sem `kid` só é aceito quando o JWKS tem exatamente uma chave de assinatura para o `alg` dele (uma chave RSA para `RS*` e `PS*`, uma chave da curva para `ES*`); senão é recusado, e ele nunca faz o app ler o JWKS. A mesma regra vale para os bearer tokens da estratégia `:oidc`. |
| Core 3.1.3.3 | O `token_type` da resposta é `Bearer`, em qualquer caixa. |

## Logins que falham

O `oidc.complete` levanta `Boto::OAuth2::LoginError` quando o callback não passa nas conferências, inclusive um código que o provedor recusa (reusado, expirado). Ele responde `401` sem detalhe: o motivo fica na mensagem do erro, para o log, e nunca chega à resposta. O callback não precisa de `rescue`.

Um erro que o provedor manda no callback (`error`) levanta `Boto::OAuth2::ProviderError`, também um `LoginError`, com o `code` do provedor. O `Boto::Oidc::InteractionRequired`, do login silencioso, é um `ProviderError` também.

## Segurança

O boot recusa, citando o nome da opção na mensagem:

- uma opção desconhecida, `response_type` (só existe o fluxo de código), ou um `params:` ou `token_params:` que define um parâmetro do protocolo;
- um provedor sem `client_id` ou sem `redirect_uri`;
- `issuer_template` sem URL de `discovery:`, e `discovery: false` sem os endpoints;
- um endpoint que não é `https`, a menos que o `allow_http` permita (veja abaixo);
- `algorithms` com `none`, ou com um algoritmo HS* sem um `client_secret` do tamanho que o hash exige;
- `client_secret_basic`, `client_secret_post` ou `client_secret_jwt` sem `client_secret` (o último com pelo menos 32 bytes), e `private_key_jwt` sem `private_key`;
- um `claims_request` que não bate com o formato do parâmetro `claims`;
- `:oidc` sem `:sessions` declarado antes, e um `login_path:` que não é uma rota com `skip :auth`.

Algumas escolhas funcionam, mas enfraquecem o login. O boot avisa sobre cada uma, e o `boto check` as lista, para que uma configuração mais fraca nunca passe em silêncio:

- `pkce: :plain` ou `pkce: false`;
- `nonce: false`, `check_azp: false` ou `require_iss_param: false`;
- `allow_http: true` fora de development e test;
- `response_mode: :form_post`;
- `keep_tokens: true`;
- `leeway` acima de 300 s, ou `state_ttl` acima de 3600 s;
- `issuer_template` sem `tenants:`;
- `algorithms` com um algoritmo HS*, já que quem tem o `client_secret` pode forjar um `id_token`;
- `rotate_session: false`, que mantém a sessão e permite o fixation de sessão.

O `allow_http` vem `nil` por padrão. Em development e test, `http` é aceito só para `localhost` e `127.0.0.1`. Em qualquer outro lugar, as URLs têm de ser `https`.

Os segredos são lidos uma vez, no start. As mensagens citam a opção, nunca o valor.

## Testes

Os testes gerados trocam o `oidc` por um dublê, então rodam sem provedor. Para rodar um login real, sem rede, a gem tem dois fakes Rack em `lib`:

```ruby
provider = Boto::Oidc::Testing::FakeProvider.new(client_id: "painel", client_secret: "secret",
                                                 redirect_uri: "https://painel.test/login/corp/callback")
```

- `Boto::Oidc::Testing::FakeProvider` é um provedor OpenID: discovery, JWKS, o endpoint de token com um `id_token` e `/userinfo`. O `next_id_token` faz o próximo `id_token` sair errado, para testar a recusa.
- `Boto::OAuth2::Testing::FakeServer` é um servidor OAuth 2.0 com o mesmo tipo de parâmetros. O `serve_api(path, body)` responde `GET` numa rota com um token que o servidor emitiu, e `fail_next(endpoint, error)` faz a próxima chamada falhar.

A opção `client_factory:` do `plugin.use :oidc` leva as chamadas HTTP do projeto a esses fakes. A montagem completa está em `gems/boto-rb-oidc/test/support/oidc_app_fixtures.rb`.

O teste de integração com o Keycloak (`gems/boto-rb-oidc/test/integration/keycloak_test.rb`) roda o login, o token bearer, as credenciais de cliente e o logout num Keycloak de verdade. Ele é pulado a menos que `BOTO_TEST_KEYCLOAK_URL` aponte para um; a CI sobe o Keycloak com o realm de `test/integration/realm.json`.
