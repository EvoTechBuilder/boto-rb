# store

The store of the [Boto tutorial](https://evotechbuilder.github.io/boto-rb/getting-started/), as it is at the end of
chapter 11. This folder is written by `site/_tutorial/replay.sh`: change the tutorial, not these files.

| Project | Template | What it does |
|---|---|---|
| `catalog` | library | Price rules shared by the other projects, without a database |
| `sales` | webapi | Products and orders, with schemas, a business rule in an operation and a bearer token |
| `storefront` | web | The products page, with a buy button that places the order without reloading, and the Boto logo |
| `gateway` | gateway | One port for everything in development: `/sales` and `/storefront` |

## What it shows of Boto

- A solution with a library, an API, a web project and a gateway, with explicit references in the `Botofile`.
- `Boto::Endpoint`, schemas, `Boto::Operation`, models, repositories and migrations (`boto-rb-data`, SQLite).
- `:auth` with a bearer token, and tests inside each project.
- Views and components rendered on the server and updated in the browser (`boto-rb-web`), with the logo served from
  `src/assets/` through `asset_path`.
- The management UI next to `bin/dev`, and `boto deploy prepare` with the `Dockerfile` of `sales`.

## Running

Needs Ruby 4.0 (see `.ruby-version`).

```bash
bin/setup        # bundle install and the migrations
bin/dev          # the whole solution; the gateway answers on 127.0.0.1:3000
bin/boto test    # the tests of every project
```

## Access

The `sales` API asks for a bearer token. In development the token is `dev-token`
(`apps/sales/config/environments/development/plugins.rb`); in production it comes from `API_TOKENS`. The products page
asks for no login.

| What | Where | How to get in |
|---|---|---|
| Products page | <http://127.0.0.1:3000/storefront/products> | no login |
| `sales` API | <http://127.0.0.1:3000/sales> | header `Authorization: Bearer dev-token` |
| Management UI | <http://127.0.0.1:3900> | no login in development |

## Requests

The database starts empty. Add products through `sales`, then open the products page:

```bash
curl -s -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" \
  -d '{"name":"Caneca","price":"19.90"}' 127.0.0.1:3000/sales/products
curl -s -H "Authorization: Bearer dev-token" 127.0.0.1:3000/sales/products/1
curl -s -X POST -H "Authorization: Bearer dev-token" -H "Content-Type: application/json" \
  -d '{"product_id":1,"quantity":2}' 127.0.0.1:3000/sales/orders
```
