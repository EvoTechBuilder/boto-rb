---
title: Errors
parent: Guide
lang: en
permalink: /guide/errors/
nav_order: 10
---

# Errors

Error responses follow the *Problem Details* format
([RFC 9457](https://www.rfc-editor.org/rfc/rfc9457)), with
`content-type: application/problem+json`:

```json
{ "type": "about:blank", "title": "Unprocessable Content", "status": 422,
  "errors": [{ "param": "id", "message": "must be greater than or equal to 1" }] }
```

| Situation | Status |
|---|---|
| Invalid param or body | `422`, with the list of `errors` |
| Route not found | `404` |
| Unsupported verb | `405`, with the `Allow` header |
| `not_found`, `bad_request`, `unprocessable`, `unauthorized` in the endpoint | `404`, `400`, `422`, `401` |
| `authorize` that denies | `403` |
| Endpoint's `rate_limit` exceeded | `429`, with `Retry-After` |
| Unhandled exception | `500`, with details only in development |
