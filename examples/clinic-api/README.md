# clinic-api

A clinic's scheduling API: doctors, specialties and appointments, used by partners (other systems that book for their
patients) and by administrators, who issue the partner keys.

| Project | Template | What it does |
|---|---|---|
| `domain` | library | Free slots of a doctor and the booking rules (no database, no routes) |
| `scheduling` | webapi | The REST API, the admin sign-in and the partner keys, with the database |

## What it shows of Boto

- **A library shared by a webapi:** `scheduling` references `domain` in the `Botofile` and uses its operations. The
  rules of a slot live in one place, and `boto check` refuses any use of a project that is not referenced.
- **Versions:** `v1` is deprecated, with `Deprecation` and `Sunset` headers (`app.api_version :v1, deprecated: true,
  sunset:`). `v2` is the current one.
- **Partner keys (`X-API-Key`):** an administrator issues a key and it is shown once. The database keeps only its
  SHA-256 digest, and a revoked partner stops working at once.
- **Admins with a named JWT strategy:** `authenticate :admin` on the admin routes. The sign-in issues a token with
  `app.plugin(:auth).issue_token(..., strategy: :admin)` and `Authorization: Bearer <token>` is checked against the
  `:admin` strategy only.
- **Limit per partner:** `:rate_limit` counts the requests of each partner (300 per minute); the sign-in is limited
  per e-mail (5 per minute).
- **Docs:** the OpenAPI document at `/openapi.json`, with the access described in it, and two pages for it: `/docs`
  (Swagger UI) and `/scalar` (Scalar).
- **Telemetry:** `:telemetry` sends the requests, the operations and the N+1 queries to the management UI, which
  `boto run` serves on port 3900.

## Running

Needs Ruby 4.0 (see `.ruby-version`).

```bash
bundle install   # the gems of the solution
bin/setup        # local secrets, the database and the demo data (.env.development.local, mode 0600)
bin/boto run     # the whole solution: the API on port 3000 and the management UI on port 3900
```

`bin/setup` never overwrites `apps/scheduling/.env.development.local`, and it can run again.

## Access

The demo accounts exist only with `BOTO_DEMO=1`, which `bin/setup` writes. They are public on purpose: they reach the
demo data and nothing else.

| What | Where | How to get in |
|---|---|---|
| Partner API | <http://127.0.0.1:3000/v2/doctors> | header `X-API-Key: demo-partner-key-2026` |
| Administrator | `POST` <http://127.0.0.1:3000/admin/sessions> | `admin@clinic.example` / `demo-password-2026`, then `Authorization: Bearer <token>` |
| Swagger UI | <http://127.0.0.1:3000/docs> | the OpenAPI document, with the access described in it |
| Scalar | <http://127.0.0.1:3000/scalar> | the same document |
| Management UI | <http://127.0.0.1:3900> | the panel: the services, the routes and the traces of `scheduling` |

`GET /demo` lists both accounts while `BOTO_DEMO=1` is set.

## Requests

```bash
# the administrator signs in (the token lasts one hour)
token=$(curl -s -X POST -H "Content-Type: application/json" \
  -d '{"email":"admin@clinic.example","password":"demo-password-2026"}' 127.0.0.1:3000/admin/sessions |
  ruby -rjson -e 'print JSON.parse(STDIN.read)["token"]')

# the administrator issues a partner key: the key comes back only in this response
curl -s -X POST -H "Authorization: Bearer $token" -H "Content-Type: application/json" \
  -d '{"name":"Clinica Norte"}' 127.0.0.1:3000/admin/partners

# the free slots of a doctor on a day: curl -H "X-API-Key: ..." "127.0.0.1:3000/v2/doctors/1/slots?date=2026-12-14"
# the partner books one of them (starts_at is an ISO 8601 time)
curl -s -X POST -H "X-API-Key: demo-partner-key-2026" -H "Content-Type: application/json" \
  -d '{"doctor_id":1,"patient_name":"Ana Silva","starts_at":"2026-12-14T09:00:00Z"}' 127.0.0.1:3000/v2/appointments

# the same routes of v1 answer with the Deprecation and Sunset headers
curl -s -D - -o /dev/null -H "X-API-Key: demo-partner-key-2026" 127.0.0.1:3000/v1/doctors
```

The key issued above is the partner's: keep it, because it cannot be read again. Revoke a partner with
`DELETE /admin/partners/:id` (the administrator's token).

## Tests

```bash
bin/boto test    # the tests of every project (Minitest)
bin/boto check   # isolation, the Gemfile.projects and the plugins' gems
script/smoke     # sets the solution up as a fresh clone, runs it and makes the requests above; the CI runs it
```
