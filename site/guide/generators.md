---
title: Generating code
parent: Guide
lang: en
permalink: /guide/generators/
nav_order: 20
---

# Generating code

`boto generate` (or `boto g`) creates the file in the right folder, with the project's namespace, and the test in `test/`. This page shows the commands, the field types and the endpoint conventions.

```bash
boto g schema catalogo product name:string price:float tags:[string] available_on:date?
boto g endpoint catalogo products/show          # GET /products/:id, --returns product
boto g endpoint catalogo products/publish post /products/:id/publish
boto g operation catalogo create_product
boto g model catalogo product id:integer name:string
```

- **Field types:** `string`, `integer`, `float`, `boolean`, `date`, `time`, lists (`[type]`) and other schemas of the project by name. A `?` at the end makes the field optional.
- **Generated tests:** they fail with `flunk` until they are written, so they never pass green without an assertion. `--skip-tests` skips the test in one command, and `generators tests: false` in the Botofile turns it off for the solution, with a per-project exception in `generators: { tests: true }`.
- **Endpoints by convention:** without a verb and route, the action's name decides: `index` (`GET /products`), `show` (`GET /products/:id`), `create` (`POST /products`), `update` (`PATCH /products/:id`), `destroy` (`DELETE /products/:id`) and `search` (`QUERY /products/search`). The schemas `product`, `product_input` and `product_filter` are used when they exist (`--no-body` and `--no-returns` turn them off), and the output summarizes what was decided. Another action requires a verb and route. `:id` and `:<something>_id` without a type become `Integer`.
- **Existing files:** they are never overwritten without `--force`.
- **Operations:** they are verbs without a folder (`create_product`), because endpoints and operations share the project's namespace.
