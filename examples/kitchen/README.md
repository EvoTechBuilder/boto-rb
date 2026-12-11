# kitchen

A restaurant: the waiter builds a table's order on a phone and the kitchen sees it on the board, live, and moves each order along.

| Project | Template | What it does |
|---|---|---|
| `menu` | library | Dishes, stations and the rules that need no database: the order total and the status moves |
| `kitchen` | web | Sessions and sign-in, the waiter's order page, the order page, the kitchen board, the cook's menu page, and the management telemetry |

## What it shows of Boto

The `web` template, page by page (the table below lists the pieces):

- Sign-in with a native form: `POST /login` takes the form (`form: true`), the page sends its CSRF token, and the
  answer is a redirect (`redirects`). The session keeps the user's id; `:sessions` and `:csrf` protect every action.
- Live updates: the board and the order page subscribe to their channels (`subscribe`) over `:pubsub`. An order that
  is placed or moved reaches the open screens without a reload.
- Components with state in the browser: the draft of an order survives a reload (`store: :session`), the station
  filter of the board stays on that screen (`store: :local`), and the theme is kept in a cookie (`store: :cookie`).
- Calls between the view and the endpoints: `source` fills the cards and the header, and `call_endpoint` places,
  advances and refreshes orders. A 422 or 409 stays on the page with its message.
- Helpers that run in the browser too (`client def`), and the browser commands (`browser.focus`, `browser.navigate`,
  `browser.copy`).
- Roles on the endpoint, never in the view: only the waiter places an order and only the cook advances one or adds a dish.
- Telemetry in development: `:telemetry` sends each page and each action to the management UI, which shows their
  series next to the services.
- CSS with Tailwind (`--css tailwind`, gem `tailwindcss-ruby`), and a smoke test of the whole flow (`script/smoke`).

## Running

Needs Ruby 4.0 (see `.ruby-version`).

```bash
bin/setup        # bundle install, local secrets, database and the demo data
bin/boto run     # the whole solution, and the management UI (bin/dev does the same)
bin/boto test    # the tests of every project
```

`bin/setup` writes `apps/kitchen/.env.development.local` with a random secret and `BOTO_DEMO=1`, and never overwrites it.

## Access

The demo accounts exist only with `BOTO_DEMO=1`, and are public on purpose: they open nothing but the demo menu and
orders, and cannot change their password. The sign-in page lists them under "Acesso de demonstração", read from
`GET /demo`.

| What | Where | How to get in |
|---|---|---|
| Waiter | <http://127.0.0.1:3000/login> | `waiter@kitchen.example` / `demo-password-2026`: the new order page at `/orders/new` |
| Cook | <http://127.0.0.1:3000/login> | `cook@kitchen.example` / `demo-password-2026`: the board at `/board` and the menu at `/dishes/new` |
| Management UI | <http://127.0.0.1:3900> | No sign-in in development: the `kitchen` service shows its pages and actions |

Open the board in one window and place an order in another: the card appears on the board at once. Advancing it on
the board updates the order page of the waiter.

## Pieces of boto-rb-web by page

| Page | Who | Pieces |
|---|---|---|
| `GET /login` (layout `bare`) | everyone | Native form to `POST /login` with `form: true` and the page's `csrf_token`; the demo accounts from `GET /demo` and the `fill(role:)` action; the `failed` param shows the error |
| `GET /orders/new` | waiter | `form :order` of the create endpoint with `store: :session` (table and lines survive a reload); `f.label`, `f.input`, `f.error`, `f.errors` and `f.submit`; `submit(:order, items:)`, a 422 on the table next to its field (with the focus) and the others above the form; `computed def total`; the `kitchen-dish-picker` component (`prop` and `emit :added`); `browser.navigate` to the new order |
| `GET /orders/:id` | waiter | `subscribe { "order:#{id}" }` (the status changes live); `browser.copy` on the order code |
| `GET /board` | cook | `subscribe { "orders" }` (the queue); the `kitchen-order-card` component with `source` of the order and its own `subscribe`; `call_endpoint` of the advance endpoint, with `emit :advanced` so the board reloads; the station filter in `state :station, store: :local`; the `waiting` helper (`client def`) on each card |
| `GET /dishes/new` | cook | `form :dish` of the create endpoint, one field of each type from its body schema: a text with `maxlength`, `f.select` of `Kitchen::Dish::STATIONS` (the schema's `enum:`), a decimal with `step` and an integer with `min`/`max`; `submit(:dish)` adds the dish to the list and `reset(:dish)` clears the form; a 422 goes next to its field |
| Layout `application` (every page but the login) | signed in | `kitchen-current-user` with `source` of the user (and a native logout form); `kitchen-theme` with `state :theme, store: :cookie, cookie: :kitchen_theme` and the `theme` hook that copies it to `<html>` |

## Smoke test

The pages answer HTML to a browser (`Accept: text/html`) and JSON to the rest. The views' live stream is
`GET /_boto/web/events`, and it takes the snapshot of the view (the `data-snapshot` of `<boto-view>` in the page).

`script/smoke` starts the solution in development with a temporary database, signs the two demo accounts in with
the CSRF token of the login form, places an order, checks that the board's stream receives it, and checks that the
management UI has the series of `/board`. The CI runs it.
