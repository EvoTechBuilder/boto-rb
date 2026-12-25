---
title: Endpoints
parent: Guia
lang: pt-BR
permalink: /guide/endpoints/
nav_order: 3
---

# Endpoints

Um endpoint por classe, herdando de `Boto::Endpoint`. A classe declara a rota,
os params tipados e o retorno. A lógica fica em `call`, que recebe os params
como keyword args. Não existe arquivo de rotas: tudo o que está em
`src/endpoints/` é descoberto no boot.

```ruby
class Pedidos::Users::Show < Boto::Endpoint
  get "/users/:id"
  summary "Mostra um usuário"
  param :id, Integer, min: 1
  returns Pedidos::UserSchema
  errors 404

  USERS = { 1 => { id: 1, name: "Ana" } }.freeze

  def call(id:)
    USERS[id] or not_found("user #{id} not found")
  end
end
```
{: data-file="apps/pedidos/src/endpoints/users/show.rb" }

| Declaração | O que faz |
|---|---|
| `get`, `post`, `put`, `patch`, `delete`, `query` | Verbo e rota. O `HEAD` responde a partir do `get`. |
| `param :nome, Tipo, ...` | Param tipado. Os do path vêm da rota; os demais, da query string ou do corpo JSON. Opções: `required: false`, `default:`, `min:`, `max:`, `enum:` e `pattern:`. Listas usam colchetes: `[Integer]`. |
| `body Schema` | Corpo validado pelo schema, entregue ao `call` como `body:`. Com `form: true`, aceita também um formulário HTML (veja [Formulários HTML](#formulários-html)). |
| `redirects` / `redirect_to "/caminho"` | O endpoint pode responder com um redirect (veja [Redirect](#redirect)). |
| `returns Schema` / `returns [Schema]` | Serializa a saída. Sem `returns`, o retorno vira JSON direto, e `nil` vira `204`. |
| `status 201` | Status de sucesso. |
| `summary "..."` / `errors 404, 409` | Documentação no OpenAPI. |
| `skip :plugin` / `authenticate :estratégia, ...` | Exceções aos [plugins]({{ '/guide/plugins/' | relative_url }}) do projeto. `authenticate` também aceita uma [estratégia do projeto]({{ '/guide/authentication/' | relative_url }}). |
| `authorize { \|principal, id:\| ... }` | Regra de acesso depois do `:auth`: falso responde `403`. O bloco recebe o principal e os params que declarar. |
| `rate_limit limit:, period:, key:` | Limite próprio do endpoint, por um param, um campo do body ou um bloco (ex.: tentativas de login por email). Passou, `429`. |
| `middleware Classe, ...` | [Middleware]({{ '/guide/middlewares/' | relative_url }}) só deste endpoint. |
| `cookie :nome` / `sets_cookie :nome, ...` | Cookies que o endpoint lê e grava (veja [Cookies](#cookies)). |

Só os params declarados chegam ao `call`, já convertidos para o tipo.

**O verbo `query`** corresponde ao método HTTP
[QUERY](https://datatracker.ietf.org/doc/draft-ietf-httpbis-safe-method-w-body/):
seguro e idempotente como o GET, mas com a consulta no corpo. Serve para
buscas que não cabem na query string.

```ruby
class Pedidos::Users::Search < Boto::Endpoint
  query "/users/search"
  body Pedidos::UserFilterSchema
  returns [Pedidos::UserSchema]

  def call(body:) = Dominio::SearchUsers.call(body)
end
```
{: data-file="apps/pedidos/src/endpoints/users/search.rb" }

## Redirect

`redirects` declara que o endpoint pode responder com um redirect, e `redirect_to(path, status: 303)` monta a resposta: o `call` a devolve. Combina com `returns` (o endpoint devolve o valor num caso e o redirect em outro) e é recusado junto com `events`. O login do exemplo `kitchen` redireciona para o quadro ou de volta ao formulário:

```ruby
class Kitchen::Login::Create < Boto::Endpoint
  post "/login"
  skip :auth
  rate_limit limit: 5, period: 60, key: :email
  body Kitchen::LoginInputSchema, form: true
  redirects

  HOME = "/"
  FAILED = "/login?failed=true"

  def call(body:)
    result = Kitchen::Login::Authenticate.call(body, demo_enabled: Kitchen::Demo::Accounts.enabled?(app.env))
    return redirect_to(FAILED) if result.failure?

    env["rack.session"][Kitchen::Middlewares::Auth::SessionUser::USER_KEY] = result.value.id
    redirect_to(HOME)
  end
end
```
{: data-file="examples/kitchen/apps/kitchen/src/endpoints/login/create.rb" }

- **Status:** `303` por padrão (o navegador segue com um `GET`); aceita `302`, `307` e `308`, e outro valor levanta `ArgumentError`.
- **Só caminhos do mesmo site:** o caminho começa com `/`, não com `//` nem `/\`, e não tem caractere de controle. Uma URL completa levanta `ArgumentError`, então um redirect nunca leva o usuário a outro site.
- **Prefixo:** o `SCRIPT_NAME` (o `/<projeto>` do gateway) entra no `Location` sozinho: o endpoint escreve `/board`.
- **Cookies:** os `Set-Cookie` do endpoint (`set_cookie`, a sessão do `:sessions`) vão no redirect.
- **Para outro site depois de um formulário:** um `POST`, `PUT`, `PATCH` ou `DELETE` que prefere HTML e redireciona para outro site (só com um objeto que responde `boto_redirect_location`, como o `Boto::OAuth2::ExternalUrl` que o `oidc.sign_out` devolve no [OIDC]({{ '/guide/oidc/' | relative_url }})) recebe uma página de saída no lugar: `200`, `cache-control: no-store`, um `meta refresh` e um link para a URL, com os `Set-Cookie` do endpoint. O CSP `form-action 'self'` também confere o redirect que responde a um formulário e o bloquearia; a página é uma navegação comum, sem script. Um `GET`, uma requisição JSON e um redirect dentro do site mantêm o status.
- **Sem `redirects`:** o `redirect_to` levanta `ArgumentError` em development e test, com a linha a acrescentar; em produção, responde o redirect.
- **OpenAPI:** a operação ganha a resposta `303` com o header `Location` e `x-boto-redirect: true`. O [cliente TypeScript]({{ '/guide/spa/' | relative_url }}) do spa devolve `{ redirect }` nela.
- **No mesmo processo:** o `call_endpoint` de uma [view]({{ '/gems/web/pages/' | relative_url }}) recebe um `Boto::Endpoint::Redirect` (`location`, `status`), sem seguir.

## Formulários HTML

`body Schema, form: true` faz o endpoint aceitar um formulário HTML (`application/x-www-form-urlencoded`) além de JSON. O formulário posta no endpoint, sem JavaScript, e os campos passam pelo mesmo schema: `"42"` vira `Integer`, `"true"` vira `Boto::Boolean`, `"9.90"` vira `BigDecimal`, e um campo errado responde o mesmo `422`. Os nomes aninhados seguem o Rack: `address[city]` para um schema aninhado e `tags[]` para uma lista. Campos que o schema não declara, como o `authenticity_token`, são descartados.

```html
<form method="post" action="/login" class="mt-4 space-y-3">
  <input type="hidden" name="authenticity_token" [attr.value]="csrf_token">
```
{: data-file="examples/kitchen/apps/kitchen/src/views/login/show.html.erb" }

- **Caixa de seleção:** uma caixa desmarcada não é enviada, então o campo `Boto::Boolean` dela precisa de `required: false` (chega `nil`).
- **Limites:** o corpo é lido até 1 MiB (`413` acima); um corpo malformado responde `400`.
- **Com arquivos:** um schema com `Boto::FormFile` já aceita `multipart/form-data`, o formulário com arquivos; `form: true` nele é recusado no boot.
- **OpenAPI:** o `requestBody` lista `application/json` e `application/x-www-form-urlencoded`, com o mesmo schema. O cliente TypeScript do spa continua mandando JSON.

Um formulário de outro site pode postar no endpoint com o cookie da sessão. Num projeto com `:sessions`, use o plugin `:csrf`, que lê o campo `authenticity_token` do formulário; o `boto check` avisa sobre um endpoint com `form: true` num projeto com `:sessions` e sem `:csrf`, ou com `skip :csrf`.
{: .warning }

## Cookies

Um endpoint lê e grava os cookies que declara. `cookie` declara um que ele
lê; `sets_cookie` declara um que ele grava, com as opções fixas.

```ruby
class Tickets::Auth::Refresh < Boto::Endpoint
  post "/auth/refresh"
  cookie :refresh_token
  sets_cookie :refresh_token, path: "/auth", same_site: :strict

  def call
    token = get_cookie(:refresh_token) or unauthorized
    set_cookie :refresh_token, "#{token}-next", max_age: 60
    { token: token }
  end
end
```
{: data-file="apps/tickets/src/endpoints/auth/refresh.rb" }

```ruby
class Tickets::Auth::Revoke < Boto::Endpoint
  post "/auth/revoke"
  cookie :refresh_token
  sets_cookie :refresh_token, path: "/auth", same_site: :strict

  def call
    delete_cookie :refresh_token
    unauthorized
  end
end
```
{: data-file="apps/tickets/src/endpoints/auth/revoke.rb" }

- **`get_cookie(nome)`:** o cookie do request, ou `nil`.
- **`set_cookie(nome, valor, expires:, max_age:)`:** grava o cookie na
  resposta, com as opções do `sets_cookie`.
- **`delete_cookie(nome)`:** expira o cookie, com o `path:` e o `domain:`
  do `sets_cookie`. O `Set-Cookie` também vai numa resposta de erro: um
  `delete_cookie` antes do `unauthorized` apaga o cookie.
- **Padrões seguros:** `http_only: true`, `same_site: :lax` e `path: "/"`;
  `secure: true` fora de development e em HTTPS (lê o
  `X-Forwarded-Proto`). O `sets_cookie` aceita `path:`, `domain:`,
  `same_site:` (`:strict`, `:lax` ou `:none`, que exige `secure: true`),
  `http_only:` e `secure:`, conferidos no boot.
- **Prefixo de montagem:** atrás de um gateway, o projeto responde em
  `/<projeto>` (o `SCRIPT_NAME`), e o `path` do `Set-Cookie` ganha esse
  prefixo na frente: `path: "/auth"` sai como `path=/tickets/auth`, e o `/`
  padrão como `/tickets/`. Escreva o caminho como o endpoint o enxerga, sem
  o prefixo.
- **O cookie de sessão** do `:sessions` é recusado: ele é do plugin.
- **Cookie não declarado:** em development e test, `get_cookie`,
  `set_cookie` ou `delete_cookie` com um nome que a classe não declara
  levanta `ArgumentError`, com a linha que falta; o `boto check` também
  avisa.
- **OpenAPI:** um cookie lido é um parâmetro opcional `in: cookie`; os
  gravados aparecem no header `Set-Cookie` da resposta de sucesso. O
  cliente TypeScript do spa não os pede como argumento: o navegador manda
  os cookies da mesma origem.

Um cookie que autoriza uma mudança (um `post` que o lê) pode ser enviado
por um formulário de outro site. Use `same_site: :strict` nele ou o plugin
`:csrf`; o `boto check` avisa quando não há nenhum dos dois.
{: .warning }

## Versões da API

```
apps/catalogo/src/endpoints/
├── v1/products/show.rb      # Catalogo::V1::Products::Show  ->  GET /v1/products/:id
├── v2/products/show.rb      # Catalogo::V2::Products::Show  ->  GET /v2/products/:id
└── sessions/create.rb       # sem versão                    ->  POST /sessions
```

```ruby
class Catalogo::V2::Products::Show < Boto::Endpoint
  get "/products/:id"        # a pasta v2/ acrescenta o /v2
  returns Catalogo::V2::ProductSchema
end
```

- **A pasta define a versão:** não há nada para declarar. Escrever `/v2` na
  rota de um endpoint em `v2/` é erro no boot.
- **Versão obsoleta:** `app.api_version :v1, deprecated: true, sunset: "2027-06-30"`
  no `config/app.rb`. As respostas da v1 levam `Deprecation: true` e `Sunset`,
  e as operações dela saem com `deprecated` no OpenAPI.
- **OpenAPI por versão:** `/openapi/v1.json` e `/openapi/v2.json` (ao lado do
  `path:` do `:openapi`, com o mesmo `auth:`) trazem a versão e os endpoints
  sem versão; `/openapi.json` continua com tudo. O Swagger UI e o Scalar mostram
  um seletor, com a versão mais nova primeiro.
- **CLI:** `boto g endpoint catalogo v2/products/show` gera `GET /v2/products/:id`
  e procura os schemas em `src/schemas/v2/` primeiro; `boto openapi catalogo --api v2`
  grava só a v2.

O [exemplo clinic-api](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/clinic-api) mantém a `v1` obsoleta, com `Sunset`, e serve a `v2` como versão atual.
