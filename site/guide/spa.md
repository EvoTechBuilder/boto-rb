---
title: Frontend (spa)
parent: Guide
lang: en
permalink: /guide/spa/
nav_order: 16
---

# Frontend (spa)

The `spa` template creates a React frontend with Vite and TypeScript, next to the solution's APIs. This page covers what it generates, how `boto run` starts Vite with the proxy to the APIs, the typed TypeScript client that Boto writes from the OpenAPI, reading real-time events, the browser telemetry and the deploy.

## Creating and referencing APIs

```bash
boto add spa painel --refs pedidos
```

A spa only references HTTP projects, never `library` or gateway. It does not have the Ruby code folders (`endpoints/`, `models/` and the others): only the frontend. In a solution with `Gemfile.projects`, it gets a `Gemfile` and its own group in `Gemfile.projects`, generated from the project's gem list. At the end, the command asks for `npm install` in the project's folder.

## What the template generates

Inside the project folder (for example `apps/painel/`):

- `package.json`: scripts `dev` (`vite`), `build` (`tsc -b && vite build`) and `preview`. The dependencies are React, `react-dom` and `web-vitals`; the development ones are Vite, `@vitejs/plugin-react`, TypeScript, the React types and `@types/node`. The versions are pinned, without `^`.
- `vite.config.ts`: reads from the environment the base path (`BOTO_BASE_PATH`), the HMR port (`BOTO_HMR_PORT`) and the proxy map (`BOTO_PROXY`), which `boto run` sets. Outside `boto run`, the app runs on its own, on its own port, without a proxy.
- `tsconfig.json`, which points to `tsconfig.app.json` (the `src/` code) and `tsconfig.node.json` (the `vite.config.ts`, with the Node types): `tsc -b` checks both, so an error in `vite.config.ts` also breaks the build.
- `index.html`.
- `src/main.tsx`: calls `startTelemetry()` before mounting the `App`.
- `src/App.tsx`: an initial component, for you to replace.
- `config/plugins.rb`: the spa's server, with `:health` (`GET /health/live` and `GET /health/ready`) and `:telemetry, browser: {}`. See the telemetry section below.
- `Dockerfile`, `.env.example`, `.gitignore` (ignores `node_modules/`, `dist/` and `*.tsbuildinfo`).
- `README.md`, with the project's commands.

Boto also writes, from the referenced APIs, the `src/api/` folder, which is explained in the next section. It does not exist in the template: Boto itself writes it, and only Boto does.

## Running with `boto run`

```bash
boto run painel
```

In development, with a single process, `boto run` starts a Vite server for each spa. Vite receives the proxy map: each referenced API becomes a prefix, such as `/pedidos`, pointing to the port where the API is listening. The generated client calls `/pedidos/...`, Vite removes the prefix and forwards the call to the API. Because the page and the APIs respond on the same origin in dev, there is no CORS.

Vite also puts the prefix in front of the `path` of each `Set-Cookie` the API returns: a cookie with `path=/auth` comes back to the browser as `path=/pedidos/auth`, the path the client calls. A spa generated earlier gets this by copying `prefixCookiePath` and the `configure` of `proxyFor` from the `vite.config.ts` that `boto add spa` generates today.

Behind a gateway, the page lives at `/<name>/` and HMR connects directly to Vite's port. Without a gateway, the spa responds on its own port.

Outside development, or with more than one process, `boto run` does not start Vite and warns that the frontend was not started. Without `node_modules` or without `npm`, Vite does not start and `boto run` warns with the reason. The APIs stay up.

## Typed TypeScript client

For each referenced API, Boto writes two files in `src/api/<ref>/`:

- `types.ts`: the types of the API's OpenAPI schemas;
- `client.ts`: a client with one function per operation, typed by the contract. The client exports a constant with the API's name:

```ts
import { pedidos } from "./api/pedidos/client";
```

The client's base is `/<ref>`, the same prefix as Vite's proxy. A build variable `VITE_BOTO_API_<REF>` (for example `VITE_BOTO_API_PEDIDOS`) changes this base, for when the API lives on another origin. `createClient` accepts `headers`, an object or a function that returns the headers, to send a token, for example.

An operation whose endpoint has [`redirects`]({{ '/guide/endpoints/' | relative_url }}#redirect) does not follow the redirect: it returns `{ redirect }`. The browser hides the `Location` of a redirect it does not follow, so there `redirect` is `null`: the call only learns that the server redirected. Outside the browser (Node, tests), it carries the `Location`.

Two points matter:

- **Never edit `src/api/` by hand.** The folder is written only by Boto and is compared on every build. When an API's contract changes, the frontend build breaks where the client no longer matches the types. After a contract change, run `boto client` again.
- **Removed reference:** when you remove a ref from the Botofile, the old `src/api/<ref>/` folder is deleted on the next write. The `src/api/boto/` folder is never deleted for that reason.

### `boto client`

```bash
boto client painel           # writes the client of the painel spa
boto client                  # all spas (or the BOTO_PROJECT)
boto client painel --check   # only compares
```

Without `--check`, the command writes the files. With `--check`, it writes nothing: it lists the outdated files and exits with code 1 when there is any, which works as a CI step. `boto check` also fails when a spa's client is outdated.

Besides `src/api/<ref>/`, `boto client` writes three files shared by all spas:

- `src/api/boto/telemetry.ts`: the browser telemetry agent (section below);
- `src/api/boto/events.ts`: the real-time event reader;
- `src/api/boto/sockets.ts`: the WebSocket client;
- `public/.boto/operations.json`: the list of known operations, in the `<ref>.<operationId>` format. The spa's server uses the list to accept only the operations that exist, and discards the rest.

## Real-time events (SSE)

An operation that returns a server-sent events stream (declared in the endpoint with `events`, see {{ '/guide/real-time/' | relative_url }}) does not get a common request method. It gets a `subscribe`, which receives the path and query parameters (never the body), an object of handlers and options. In its general form:

```ts
const subscription = <ref>.<operation>.subscribe(
  params,
  { <event>: (data) => console.log(data) },
  { signal: controller.signal },
);

subscription.stop(); // closes the connection
```

- Each handler is optional and matches an event name; the data arrives typed by that event's schema.
- The options are `signal`, `lastEventId`, `onOpen` and `onReconnect`.
- `subscribe` returns `stop()`, the `lastEventId` received and `done`, a promise that resolves when the stream ends.

The reader lives in `src/api/boto/events.ts`. It reconnects with backoff when the connection drops, resumes from the last `id` received (with `Last-Event-ID`) and stops at the `boto.end` event, which the server sends at the end of the stream. When the server refuses the connection with a status that does not recover, the `done` promise is rejected with an `EventStreamError`, which carries `status` and `problem`.

The console of the [helpdesk example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/helpdesk) reads the agents' queue and the open conversation this way.

## WebSocket

An operation declared with `socket` (see the [real-time guide]({{ '/guide/real-time/' | relative_url }})) gets a `connect`, with the path and query parameters, the handlers of what the server sends and options:

```ts
const live = <ref>.<operation>.connect(
  params,
  { <event>: (data) => console.log(data) },
  { signal: controller.signal, onInvalid: ({ event, errors }) => console.warn(event, errors) },
);

live.send("<event>", data); // typed by event; false when the connection is not open
live.stop();
```

- The options are `signal`, `onOpen`, `onReconnect` and `onInvalid` (the server refused a message you sent, and the connection goes on).
- `connect` returns `send`, `stop()` and `done`, a promise that resolves when the server ends the conversation.
- The only header a WebSocket can carry is `Authorization: Bearer`. With any other header in the client, `done` is rejected with an error that names it.

The reader lives in `src/api/boto/sockets.ts` and reconnects with backoff. The browser hides the status of a refused connection, so the client asks the same URL with a common `GET`: a 401, 403 or 422 rejects `done` with a `SocketError`, which carries `status` and `problem`. A 404 raised inside `call` does not show up there (that `GET` gets a 426 first), so the client keeps trying.

A spa generated earlier needs these two lines in the proxy of its `vite.config.ts`:

```ts
ws: true,
rewriteWsOrigin: true,
```
{: data-file="apps/painel/vite.config.ts" }

## Browser telemetry

The generated `main.tsx` calls `startTelemetry()` before mounting the page. The agent, in `src/api/boto/telemetry.ts`, sends to the spa's server:

- the Web Vitals (LCP, INP, CLS, FCP and TTFB, measured with `web-vitals`);
- the JavaScript errors, with the origin and the stack;
- the latency of each call made by the generated client, with the `traceparent` when sampling picks the call.

The agent only turns on when the page has `<meta name="boto-telemetry">`, with the endpoint and the sampling rates. The spa's server puts this tag in the HTML. In development, without the tag, the agent reads the same settings from `<base>_boto/telemetry.json`, which `boto run` serves; a 404 there means off. Without the tag and without that file, `startTelemetry()` does nothing.

- `setRoute(route)` says which route of the page the measurements belong to; your application calls this function when the route changes.
- `recordCall` and `traceHeaders` are used by the generated client; you do not need to call them.
- The events sit in a queue of up to 200 and are sent every 30 seconds, in a batch. The queue is sent before the route changes, so no event falls into the next page.

The events arrive at `POST <base>_boto/rum`, on the spa's own server. The server filters the origin, limits the size and the rate per IP, masks tokens, emails and long numbers, and only accepts operation names that are in `operations.json`. Then it aggregates and forwards to the management UI, with the monitor's token (see {{ '/guide/running/' | relative_url }}). The browser never talks to the management UI directly. In development, with the management UI in the bundle, the same beacons go through the `boto run` proxy to the management UI (`/spas/<name>/rum`).

The settings live in the spa's `config/plugins.rb`, in `:telemetry`:

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry, browser: {}
end
```

The `browser:` options (sampling for the page and the traces) are the ones the plugin reads in the `boto-rb-telemetry` gem. With `browser: { sample: 1.0 }` in production, `boto check` warns.

## Deploy

The spa's `Dockerfile` has three stages, built from the solution's root:

1. **prepare** (Ruby): runs `boto deploy prepare <spa>`, which copies the project and its refs, with the `src/api/` as it was at copy time.
2. **assets** (Node 22): runs `npm ci` and `npm run build`. That is why `package-lock.json` must be committed: `npm ci` fails if it does not match `package.json`.
3. **final image** (Ruby): runs `bundle exec boto deploy`, with `BOTO_ENV=production`, as an unprivileged user. Copies the `dist/` generated in the previous stage into the project.

In production, `boto deploy` serves `dist/` as a service, with the plugins of `config/plugins.rb` in front (the health and the browser telemetry). A spa goes alone, without its refs: the `boto deploy prepare` copy carries the `src/api/` as it was at copy time.

See {{ '/guide/deploy/' | relative_url }} for the rest of the solution's deploy.
