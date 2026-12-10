# Examples

Each folder here is a complete solution made with the Boto CLI, and you can run it on your machine. They show Boto in
use: templates, references between projects, authentication, live events and deploy.

To run one, enter its folder and follow its README. The usual steps are:

```bash
bin/setup   # local secrets, the database and the demo data
bin/dev     # the whole solution, in one process
```

Needs Ruby 4.0 (see `.ruby-version`). When a README asks for `bundle install` first, run it before `bin/setup`.

| Example | What it shows | Demo access |
|---|---|---|
| [store](store/) | A library, a webapi, a web project and a gateway; models, repositories and migrations; a bearer token; views and components rendered on the server; `boto deploy prepare` for the `sales` image. | Bearer token `dev-token` for the `sales` API, in development (no `BOTO_DEMO`). The products page needs no login. Management UI at <http://127.0.0.1:3900>. |
| [taskboard](taskboard/) | A team board: sign-up and sign-in with a JWT, `Boto::Operation` publishing on each board's channel, server-sent events, a `query` search and a React frontend with a typed client. | `demo@taskboard.example` / `demo-password-2026`, with `BOTO_DEMO=1` (`bin/setup` writes it). |
| [clinic-api](clinic-api/) | A library shared by a webapi; API versions with a deprecated `v1`; partner keys (`X-API-Key`); an admin with a named JWT strategy; a limit per partner; OpenAPI with Swagger UI and Scalar; telemetry. | Partner key `demo-partner-key-2026` and `admin@clinic.example` / `demo-password-2026`, with `BOTO_DEMO=1` (`bin/setup` writes it). Management UI at <http://127.0.0.1:3900>. |
| [kitchen](kitchen/) | A restaurant made with the `web` template, without Node: a waiter's order page and a kitchen board that update live, sign-in with a native form and CSRF, components in the layout, state kept in the session, in local storage and in a cookie, and Tailwind. | Waiter `waiter@kitchen.example` and cook `cook@kitchen.example`, both `demo-password-2026`, with `BOTO_DEMO=1` (`bin/setup` writes it). Management UI at <http://127.0.0.1:3900>. |
| [helpdesk](helpdesk/) | Customer support: a webapi with JWT and a refresh token in a cookie, live queue and conversation over server-sent events, uploads, and a React console; in production, two processes share the events through Redis. | Customer `customer@helpdesk.example` / `demo-customer-2026` and agent `agent@helpdesk.example` / `demo-agent-2026`, with `BOTO_DEMO=1` (`bin/setup` writes it). Management UI at <http://127.0.0.1:3900>. |
