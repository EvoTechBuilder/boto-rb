---
title: Endpoints
parent: Guide
lang: en
permalink: /guide/endpoints/
nav_order: 3
---

# Endpoints

One endpoint per class, inheriting from `Boto::Endpoint`. The class declares the route, the typed params and the return value. The logic lives in `call`, which receives the params as keyword args. There is no routes file: everything in `src/endpoints/` is discovered at boot.

```ruby
class Pedidos::Users::Show < Boto::Endpoint
  get "/users/:id"
  summary "Shows a user"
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

| Declaration | What it does |
|---|---|
| `get`, `post`, `put`, `patch`, `delete`, `query` | Verb and route. `HEAD` answers from `get`. |
| `param :name, Type, ...` | Typed param. Path params come from the route; the others come from the query string or the JSON body. Options: `required: false`, `default:`, `min:`, `max:`, `enum:` and `pattern:`. Lists use brackets: `[Integer]`. |
| `body Schema` | Body validated by the schema, passed to `call` as `body:`. |
| `returns Schema` / `returns [Schema]` | Serializes the output. Without `returns`, the return value becomes JSON as is, and `nil` becomes `204`. |
| `status 201` | Success status. |
| `summary "..."` / `errors 404, 409` | Documentation in the OpenAPI. |
| `skip :plugin` / `authenticate :strategy, ...` | Exceptions to the project's [plugins]({{ '/guide/plugins/' | relative_url }}). `authenticate` also accepts a [project strategy]({{ '/guide/authentication/' | relative_url }}). |
| `authorize { \|principal, id:\| ... }` | Access rule after `:auth`: false answers `403`. The block receives the principal and the params it declares. |
| `rate_limit limit:, period:, key:` | The endpoint's own limit, by a param, a body field or a block (e.g. login attempts by email). Over the limit, `429`. |
| `middleware Class, ...` | [Middleware]({{ '/guide/middlewares/' | relative_url }}) only for this endpoint. |

Only the declared params reach `call`, already converted to their type.

**The `query` verb** corresponds to the HTTP method
[QUERY](https://datatracker.ietf.org/doc/draft-ietf-httpbis-safe-method-w-body/):
safe and idempotent like GET, but with the query in the body. It is for
searches that do not fit in the query string.

```ruby
class Pedidos::Users::Search < Boto::Endpoint
  query "/users/search"
  body Pedidos::UserFilterSchema
  returns [Pedidos::UserSchema]

  def call(body:) = Dominio::SearchUsers.call(body)
end
```
{: data-file="apps/pedidos/src/endpoints/users/search.rb" }

## API versions

```
apps/catalogo/src/endpoints/
├── v1/products/show.rb      # Catalogo::V1::Products::Show  ->  GET /v1/products/:id
├── v2/products/show.rb      # Catalogo::V2::Products::Show  ->  GET /v2/products/:id
└── sessions/create.rb       # no version                    ->  POST /sessions
```

```ruby
class Catalogo::V2::Products::Show < Boto::Endpoint
  get "/products/:id"        # the v2/ folder adds the /v2
  returns Catalogo::V2::ProductSchema
end
```

- **The folder sets the version:** there is nothing to declare. Writing `/v2` in the
  route of an endpoint in `v2/` is an error at boot.
- **Deprecated version:** `app.api_version :v1, deprecated: true, sunset: "2027-06-30"`
  in `config/app.rb`. The v1 responses carry `Deprecation: true` and `Sunset`,
  and its operations come out with `deprecated` in the OpenAPI.
- **OpenAPI per version:** `/openapi/v1.json` and `/openapi/v2.json` (next to the
  `path:` of `:openapi`, with the same `auth:`) carry the version and the unversioned
  endpoints; `/openapi.json` keeps everything. Swagger UI and Scalar show a selector,
  with the newest version first.
- **CLI:** `boto g endpoint catalogo v2/products/show` generates `GET /v2/products/:id`
  and looks for schemas in `src/schemas/v2/` first; `boto openapi catalogo --api v2`
  writes only v2.
