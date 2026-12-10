# taskboard

A team board: the cards of the sprint move on everyone's screen, without a reload, when someone moves one.

| Project | Template | What it does |
|---|---|---|
| `tasks` | webapi | Accounts, boards, columns and cards, with sign-in, a short-lived JWT and live events of each board |
| `board` | spa | React screen with the typed client of `tasks`: sign-in, the board, the search and the cards moving live |

## What it shows of Boto

- Real accounts: sign-up and sign-in with a password (`Boto::Security::Password`, scrypt), a JWT issued at sign-in
  (`app.plugin(:auth).issue_token`, `:auth, strategy: :jwt`), `rate_limit` on the sign-in and `authorize` per board:
  only members see and move its cards.
- Moving a card is a `Boto::Operation` that writes in a transaction and publishes on the board's channel after the
  commit (`publish`, `:pubsub`).
- `GET /boards/:id/events` with `events` (server-sent events): the board first, then the events after its version.
- `QUERY /boards/:id/cards/search`: the search goes in the body.
- The spa's TypeScript client generated from the OpenAPI document (`boto client`, `boto client --check`), with
  `boardsEvents.subscribe` for the stream. The token stays in memory and goes in the header, the stream's too.
- Tests isolated with `test_transaction`, so an operation that publishes after its commit runs in them.

## Running

Needs Ruby 4.0 (see `.ruby-version`) and Node 24 or later.

```bash
bin/setup        # bundle install, npm ci, local secrets, migrations and the demo data
bin/dev          # the whole solution: tasks and the Vite server of board
bin/boto test    # the tests of every project
```

`bin/setup` writes `apps/tasks/.env.development.local` with random secrets and `BOTO_DEMO=1`, and never overwrites it.
`bin/setup --demo` seeds the demo data again.

## Access

The demo account exists only with `BOTO_DEMO=1`, and is public on purpose: it reaches nothing but the demo board and
cannot change its password. The sign-in screen lists it under "Acesso de demonstração", read from `GET /demo`.

| What | Where | How to get in |
|---|---|---|
| Board (spa) | <http://127.0.0.1:3001> | `demo@taskboard.example` / `demo-password-2026`, or a new account |
| `tasks` API | <http://127.0.0.1:3000> | header `Authorization: Bearer <token>` from `POST /sessions` |

Open the board in two windows and drag a card in one: it moves in the other. With the keyboard, select a card and
use the arrow keys.

## Requests

```bash
token=$(curl -s -X POST -H "Content-Type: application/json" \
  -d '{"email":"demo@taskboard.example","password":"demo-password-2026"}' 127.0.0.1:3000/sessions |
  ruby -rjson -e 'print JSON.parse(STDIN.read)["token"]')
curl -s -H "Authorization: Bearer $token" 127.0.0.1:3000/boards
curl -sN -H "Authorization: Bearer $token" 127.0.0.1:3000/boards/1/events     # keeps open; Ctrl-C to stop
curl -s -X PATCH -H "Authorization: Bearer $token" -H "Content-Type: application/json" \
  -d '{"column_id":3,"position":0}' 127.0.0.1:3000/boards/1/cards/1/move
curl -s -X QUERY -H "Authorization: Bearer $token" -H "Content-Type: application/json" \
  -d '{"text":"readme"}' 127.0.0.1:3000/boards/1/cards/search
```

`script/smoke` prepares `tasks` with `boto deploy prepare`, starts it in production with the demo on and makes these
requests; the CI runs it.
