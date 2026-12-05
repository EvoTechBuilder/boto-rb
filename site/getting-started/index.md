---
title: Getting started
lang: en
permalink: /getting-started/
nav_order: 2
has_children: true
---

# Getting started

This tutorial builds a small store from scratch, the solution `store`, and takes the app all the way to deploy. Each chapter starts from the state where the previous one ended, and every command and output shown was actually run with the Boto CLI.

The store has four projects, and each one shows a part of Boto. Chapter 12 adds a fifth, `backoffice`, with server-rendered pages:

```text
store/
├── libs/catalog/        library: the shared product model
├── apps/sales/          webapi: the products and orders API (refers to catalog)
├── apps/storefront/     spa: the React storefront (refers to sales)
├── apps/gateway/        gateway: serves everything on one port (refers to sales and storefront)
└── apps/backoffice/     web: server-rendered pages (chapter 12)
```

`catalog` only sees its own code. `sales` uses `catalog` because it declares it as a reference, and `storefront` consumes the `sales` API through a TypeScript client generated from the OpenAPI. The gateway puts the three together under `bin/dev`.

## What you need

- **Ruby 3.4 or newer.** The tutorial was run with Ruby 4.0.
- **Node.js with npm**, only for chapter 9 (the frontend).
- **Docker**, optional, only for chapter 11 (the image build). Without it, the rest of the tutorial works.
- A terminal and a text editor.

The commands run in the terminal. The `store/` folder is created in chapter 2, and the paths shown in the chapters are relative to it.

The examples show the real CLI output. Yours may show different dates, migration names and gem versions; that does not change what the command does.
{: .note }

## Chapters

1. [Installation]({{ '/getting-started/installation/' | relative_url }}): install the CLI and check the version.
2. [Create the solution]({{ '/getting-started/create-the-solution/' | relative_url }}): `boto new store`, the Botofile and the folders.
3. [Your first API]({{ '/getting-started/your-first-api/' | relative_url }}): the `sales` project, `bin/dev` and the test routes.
4. [Models and the database]({{ '/getting-started/models-and-database/' | relative_url }}): the `catalog` library, `boto ref`, migrations and isolation.
5. [Endpoints and schemas]({{ '/getting-started/endpoints-and-schemas/' | relative_url }}): `boto g endpoint`, schemas, params and the 404 and 422 errors.
6. [Business rules]({{ '/getting-started/business-rules/' | relative_url }}): the `place_order` operation and the orders endpoint.
7. [Testing]({{ '/getting-started/testing/' | relative_url }}): `boto test`, tests that call the endpoint directly.
8. [Securing the API]({{ '/getting-started/securing-the-api/' | relative_url }}): bearer authentication, `skip :auth` and the 401 tests.
9. [A frontend]({{ '/getting-started/a-frontend/' | relative_url }}): the `storefront` spa, the typed client and a contract change breaking the build.
10. [Gateway and monitor]({{ '/getting-started/gateway-and-monitor/' | relative_url }}): the gateway, everything on one port, and the management UI (the panel and the monitor).
11. [Deploy]({{ '/getting-started/deploy/' | relative_url }}): `boto deploy prepare`, the Dockerfile and the `sales` image.
12. [Server-rendered pages]({{ '/getting-started/server-rendered-pages/' | relative_url }}): the `web` project (`backoffice`), a view with state and actions, and a component that restocks in the browser.
