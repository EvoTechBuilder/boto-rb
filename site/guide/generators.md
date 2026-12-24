---
title: Generating code
parent: Guide
lang: en
permalink: /guide/generators/
nav_order: 21
---

# Generating code

`boto generate` (or `boto g`) creates the file in the right folder, with the project's namespace, and the test in `test/`. This page shows the commands, the field types and the endpoint conventions.

```bash
boto g schema catalogo product name:string price:float tags:[string] available_on:date?
boto g endpoint catalogo products/show          # GET /products/:id, --returns product
boto g endpoint catalogo products/publish post /products/:id/publish
boto g operation catalogo create_product
boto g model catalogo product id:integer name:string
boto g model catalogo product name:string image:attachment
boto g schema catalogo product "image:file{image/png,image/jpeg}"
boto g storage catalogo s3
```

- **Field types:** `string`, `integer`, `float`, `boolean`, `date`, `time`, `local_time` (a `Boto::LocalTime`, with the `time` column in the migration), lists (`[type]`) and other schemas of the project by name. A `?` at the end makes the field optional.
- **Files:** `attachment` in a `model` or a `migration` is a stored file (`Boto::Attachment`, in a `json` column). `file{image/png,image/jpeg}` in a `schema` is an upload (`Boto::FormFile` with those `types:`); quote it, because of the braces. `boto g storage <project> [s3|r2]` writes `config/storage.yml` (the `test` and `local` services, and the cloud one when asked), the `app.storage` lines of the environments and the storage gem in the project's Gemfile; then run `boto bundle`. See [File uploads]({{ '/guide/uploads/' | relative_url }}).
- **Jobs:** `boto g job pedidos issue_invoice order_id:integer` writes the job and its test; `boto g step pedidos invoice_open_orders` writes the step of a batch, its reader, processor and writer, and the processor's test. See [Jobs]({{ '/guide/jobs/' | relative_url }}).
- **Generated tests:** they fail with `flunk` until they are written, so they never pass green without an assertion. `--skip-tests` skips the test in one command, and `generators tests: false` in the Botofile turns it off for the solution, with a per-project exception in `generators: { tests: true }`.
- **Endpoints by convention:** without a verb and route, the action's name decides: `index` (`GET /products`), `show` (`GET /products/:id`), `create` (`POST /products`), `update` (`PATCH /products/:id`), `destroy` (`DELETE /products/:id`) and `search` (`QUERY /products/search`). The schemas `product`, `product_input` and `product_filter` are used when they exist (`--no-body` and `--no-returns` turn them off), and the output summarizes what was decided. Another action requires a verb and route. `:id` and `:<something>_id` without a type become `Integer`.
- **Existing files:** they are never overwritten without `--force`.
- **Operations:** they are verbs without a folder (`create_product`), because endpoints and operations share the project's namespace.
