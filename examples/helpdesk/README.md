# helpdesk

Customer support: a customer opens a ticket and talks to an agent, and the agents take the queue. The queue and each
conversation update live, from two processes in production.

| Project | Template | What it does |
|---|---|---|
| `tickets` | webapi | Sign-in with JWT and a refresh token in a cookie, tickets, messages, attachments, the queue and the live streams |
| `console` | spa | React screens of the customer and the agent, with the TypeScript client generated from `tickets` |

## What it shows of Boto

- Sign-in with JWT: `POST /auth/login` returns the access token and writes the refresh token in an `HttpOnly`,
  `SameSite=Strict` cookie with `path: "/auth"` (`sets_cookie`). `POST /auth/refresh` rotates both, and
  `POST /auth/logout` revokes the refresh token and deletes the cookie. Behind the console's proxy the cookie path
  gets the `/tickets` prefix, so it reaches `/tickets/auth/...`.
- Roles on the endpoint: `authorize` lets a customer see only their own tickets and only an agent take the queue or
  assign a ticket. The login has its own `rate_limit` per email, on top of the project's limit per IP.
- Server-sent events: `GET /queue/events` (the open queue) and `GET /tickets/:id/events` (the conversation) send a
  snapshot first, then each change, with `Last-Event-ID` to resume. The console reads them with
  `operation.subscribe` of the generated client.
- WebSocket: `GET /tickets/:id/typing` is a `socket` that receives `typing` flags from the customer and the agents and
  sends the flags of the others, relayed from the ticket's channel with `connect` and `relay`. The console opens it with
  `operation.connect` of the generated client; the conversation itself stays on the server-sent events.
- Pub/sub on Redis in production (`config/environments/production/plugins.rb`), so a message posted to one process
  reaches the stream held by another; in memory in development and test.
- Upload: `POST /tickets/:id/attachments` takes `multipart/form-data` with `Boto::FormFile` (PNG, JPEG or PDF, up to
  2 MiB, checked by the bytes).
- Credentials in production: the JWT secret comes from `config/credentials.yml.enc`.
- OpenAPI and Swagger UI with the demo accounts in the description, and in the management UI's monitor the
  requests, errors, traces and streams of `tickets` (`:telemetry`) and the browser telemetry of the console
  (`:telemetry, browser: {}`).

## Running

Needs Ruby 4.0 (see `.ruby-version`) and Node with npm.

```bash
bin/setup        # bundle install, npm ci, local secrets, database and the demo data
bin/boto run     # the whole solution, and the management UI (bin/dev does the same)
bin/boto test    # the tests of every project, the console's included
```

`bin/setup` writes `apps/tickets/.env.development.local` with random secrets and `BOTO_DEMO=1`, and never
overwrites it.

## Access

The demo accounts exist only with `BOTO_DEMO=1`, and are public on purpose: they open nothing but the demo tickets.
The console's sign-in page lists them under "Acesso de demonstração", read from `GET /demo`.

| What | Where | How to get in |
|---|---|---|
| Customer | <http://127.0.0.1:3001> | `customer@helpdesk.example` / `demo-customer-2026`: new ticket and my tickets |
| Agent | <http://127.0.0.1:3001> | `agent@helpdesk.example` / `demo-agent-2026`: the live queue and every ticket |
| API docs | <http://127.0.0.1:3000/docs> | No sign-in; to try a call, `POST /auth/login` with a demo account and use the token |
| Management UI | <http://127.0.0.1:3900> | No sign-in in development: the `tickets` service and the console's pages |

Sign in as the agent in one window and as the customer in another: a ticket the customer opens appears in the queue
at once, the messages of both sides reach the open conversation, and the line under it says when the other side is
typing.

## Smoke test

`script/smoke` serves `tickets` the way `boto deploy` does in production, with two processes on Redis: it prepares
the deploy folder, writes temporary credentials, seeds the demo data, opens a ticket, and posts 20 messages that
alternate between the customer and the agent. It passes when every message reaches the ticket's stream, whichever
process took each request. It also checks the typing flag across the processes: six listeners on the ticket's
typing socket, agents and the customer, must all get the customer's flag and then its stop, with the customer's
`user_id`. It needs `REDIS_URL`:

```bash
docker run -d --rm --name helpdesk-redis -p 6379:6379 redis:7-alpine
REDIS_URL=redis://127.0.0.1:6379/0 script/smoke
```

The CI runs it with a Redis service.
