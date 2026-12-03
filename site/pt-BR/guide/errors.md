---
title: Erros
parent: Guia
lang: pt-BR
permalink: /guide/errors/
nav_order: 10
---

# Erros

As respostas de erro seguem o formato *Problem Details*
([RFC 9457](https://www.rfc-editor.org/rfc/rfc9457)), com
`content-type: application/problem+json`:

```json
{ "type": "about:blank", "title": "Unprocessable Content", "status": 422,
  "errors": [{ "param": "id", "message": "must be greater than or equal to 1" }] }
```

| Situação | Status |
|---|---|
| Param ou corpo inválido | `422`, com a lista de `errors` |
| Rota inexistente | `404` |
| Verbo não suportado | `405`, com o header `Allow` |
| `not_found`, `bad_request`, `unprocessable`, `unauthorized` no endpoint | `404`, `400`, `422`, `401` |
| `authorize` que nega | `403` |
| `rate_limit` do endpoint estourado | `429`, com `Retry-After` |
| Exceção não tratada | `500`, com detalhes só em development |
