---
title: Real time (SSE and WebSocket)
parent: Guide
lang: en
permalink: /guide/real-time/
nav_order: 8
---

# Real time (SSE and WebSocket)

How an endpoint sends events with server-sent events (SSE) or talks both ways over a WebSocket, the pub/sub that feeds them, and the limits and guarantees of each.

## Server-sent events

An endpoint declares the events it sends and returns a `stream`. `subscribe`
comes before the snapshot: anything published between the two stays in the queue, and
`after:` discards what the snapshot already showed.

```ruby
class Pedidos::Orders::Updates < Boto::Endpoint
  get "/orders/:id/updates"
  param :id, Integer
  events status: OrderStatusSchema, item: ItemSchema

  def call(id:)
    updates = subscribe("orders:#{id}")
    order = Orders.find(id) or not_found

    stream(updates) do |events|
      events.emit :status, order, id: order.version
      events.forward updates, after: order.version
    end
  end
end
```
{: data-file="apps/pedidos/src/endpoints/orders/updates.rb" }

Any endpoint, operation or middleware in the project publishes to the channel:

```ruby
publish("orders:#{order.id}", :status, order, id: order.version)
```

- **Parts:** `events.emit(event, data, id:)`, `events.forward(subscription,
  after:)` (passes on what arrives, with heartbeat while it waits),
  `events.close(reconnect: false)` (sends `boto.end`) and `events.last_id` (the
  `Last-Event-ID` of a client that reconnected). `events` does not combine with `returns`,
  `body` or `status`.
- **Pub/sub:** `plugin.use :pubsub` in `config/plugins.rb`. Without `store:`, the
  queue stays in memory and serves the whole solution in one process (dev, or
  production with one process). With several processes, use
  `store: Boto::Redis::PubSubStore.new(url: -> { plugin.env.fetch("REDIS_URL") }, solution: "loja")`
  (`boto-rb-redis` gem); `boto check` warns about it. The lambda is read on the plugin's
  start, so `boto check` and `boto openapi` build the app without `REDIS_URL`. `publish` inside a
  `transaction` raises an error: publish after the commit. In tests, isolate with
  `test_transaction` (see [Database]({{ '/guide/database/' | relative_url }})), which lets that `publish` run.
- **Limits** (`config/app.rb`): `app.streams heartbeat: 15,
  max_duration: 3600, max_connections: 1_000, max_per_client: 20,
  queue_size: 100`. Above them, 503 or 429 with `Retry-After`. A client that
  does not read fills the queue and is disconnected (`overflow`); it reconnects with
  `Last-Event-ID`.
- **Shutdown:** the drain refuses new streams, closes the open ones and cuts off, within
  the deadline, the ones that have not finished. The client reconnects to another process.
- **TypeScript client:** each operation with events gets a typed `subscribe`,
  which reconnects with backoff and stops at `boto.end`.

  ```ts
  const sub = pedidos.ordersUpdates.subscribe({ id: 42 }, {
    status: (order) => setStatus(order.status),
    item: (item) => addItem(item),
  });
  sub.done.catch(showError); // 4xx: stopped for good
  sub.stop();
  ```

**Guarantees and limitations:**

- Delivery is at most once: neither memory nor Redis Pub/Sub keeps events.
  Replay after a drop is the project's job (the snapshot with `after:`).
- Authorization applies when the stream opens; a revoked permission lasts until
  `max_duration`.
- `max_connections` and `max_per_client` are per process, not global.
- The default of 1,000 connections is provisional: the `sse` benchmark measures about
  110 KiB per idle stream, and the delivery p99 grows on a channel with thousands
  of subscribers (see `benchmarks/README.md`).

The [taskboard example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/taskboard) uses it: moving a card publishes on the board's channel, and `GET /boards/:id/events` streams it to every open window. The [helpdesk example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/helpdesk) serves its queue and each conversation from two processes in production, with the Redis store.

## WebSocket

When the client also sends messages on the same connection (a chat, a shared editor), the endpoint declares a `socket` and returns `connect`. When only the server talks, prefer SSE: it is plain HTTP, resumes with `Last-Event-ID` and costs half the memory.

```ruby
class Chat::Rooms::Live < Boto::Endpoint
  get "/rooms/:id/live"
  param :id, Integer
  socket receives: { message: Chat::Msg }, sends: { message: Chat::Msg }

  def call(id:)
    room = subscribe("rooms:#{id}")

    connect(room) do |socket|
      socket.relay room
      socket.each do |message|
        publish("rooms:#{id}", :message, { text: message.data.text })
      end
    end
  end
end
```
{: data-file="apps/chat/src/endpoints/rooms/live.rb" }

`receives` is what the client may send and `sends` is what the server may send, each event with its schema. Everything before `connect` is still HTTP: a `not_found` in `call` answers a JSON 404. A common `GET` on the route also runs `call`, before the 426 that asks for the upgrade, so keep what changes state inside the block. The endpoint is a `get`, and `socket` does not combine with `returns`, `body`, `status` or `events`.

- **`socket.each { |message| }`** hands over one message at a time, already validated, with `message.event`, `message.data` and `message.id`. A message that does not match the schema never reaches the block: the client gets a `boto.error` with the errors and the connection goes on.
- **`socket.relay(subscription, after:)`** sends to the client, in the background, what arrives on the channel.
- **`socket.emit(event, data, id:)`** sends one event.
- **`socket.close`** ends the connection; so does the end of the block. `socket.close(reconnect: true)` ends it and makes the generated client connect again. `socket.closed?` tells whether it ended.
- **Subscriptions:** the ones the endpoint opens, before `connect` or inside the block, are closed with the connection.
- **Loops:** a block that emits in a loop without waiting for anything holds the reactor, and the other requests of the process with it. Wait between the sends (a subscription, a `sleep`).

On the wire, each message is a JSON text: `{"event":"message","data":{"text":"hi"},"id":1}`, with an optional `id`. Binary messages are refused.

### Settings

```ruby
app.sockets origins: %w[https://painel.loja.com], max_message_size: 64 * 1024, messages_per_second: 50
```
{: data-file="apps/chat/config/app.rb" }

The heartbeat, the maximum duration, the queue and the connection limits come from `app.streams`, and sockets and SSE streams share the same slots. The heartbeat is a ping, which the browser answers on its own.

`messages_per_second` slows a client down: the message over the limit waits for the next second, none is lost, and the client's sends wait too. Only an excess of frames (10 times the limit) closes the connection.

### Security

- **Origin:** the browser does not apply CORS to a WebSocket and sends the cookies along, so the `Origin` is always checked, before the `:auth`. An origin other than the API's own gets a 403, unless it is in `origins:`. `"*"` is refused at boot. A client that sends no `Origin` (not a browser) passes.
- **Token:** the browser cannot send `Authorization` on a WebSocket. The generated client sends the Bearer token as a subprotocol (`boto.bearer.<token in base64url>`), and Boto hands it to the `:auth` as `Authorization`. Never put the token in the query string, which ends up in logs. The `:telemetry` does not log the subprotocol; check that your ingress does not log `Sec-WebSocket-Protocol` either.
- **Permission:** `authorize` and `rate_limit` apply when the connection opens. A revoked permission lasts until `max_duration`, unless you [drop the connection](#dropping-someone-who-lost-access).
- **In development**, a spa talks through the Vite proxy, which rewrites the `Origin`: a wrong `origins:` only shows up without the proxy.

### Close codes

| Code | When | The generated client |
|---|---|---|
| `1000` | the block ended or `socket.close` | stops, `done` resolves |
| `1001` | shutdown, `max_duration`, a client that stopped answering or `socket.close(reconnect: true)` | reconnects |
| `1002` | invalid frame | stops, `done` rejects |
| `1003` | binary message | stops, `done` rejects |
| `1007` | text that is not UTF-8 or not a JSON message | stops, `done` rejects |
| `1008` | more than 10 frames per message allowed by `messages_per_second` | stops, `done` rejects |
| `1009` | larger than `max_message_size` | stops, `done` rejects |
| `1011` | error in the block (the message goes only to the log and to the monitor) | reconnects |
| `1013` | the client does not read and its queue filled up, or the pub/sub went down | reconnects |

### TypeScript client

```ts
const live = chat.roomsLive.connect({ id: 7 }, {
  message: (message) => addMessage(message),
}, { onInvalid: ({ event, errors }) => showErrors(event, errors) });

live.send("message", { text: "hi" }); // false when the connection is not open
live.done.catch(showError);           // refused for good (401, 403, a fatal code)
live.stop();
```

`send` is typed by event and does not keep messages while the connection is down: it returns `false`. The [frontend guide]({{ '/guide/spa/' | relative_url }}) has the details.

### Reloading after a reconnection

What is published while the client reconnects does not reach it. `onOpen` runs on every connection, the first one included, so load the state there with a common `GET`:

```ts
const live = chat.roomsLive.connect({ id: 7 }, {
  message: (message) => addMessage(message),
}, { onOpen: () => chat.roomsShow({ id: 7 }).then(setRoom).catch(showError) });
```

A message can arrive both in the `GET` and in the socket: ignore the one you already have, by its id. When the client only listens, SSE resumes on its own with `Last-Event-ID`.

### Dropping someone who lost access

`authorize` runs only when the connection opens. To apply a revoked permission at once, publish on a channel of the user and close with `reconnect: true`: the client connects again, and this time `authorize` answers the 403 that stops it.

```ruby
class Chat::Rooms::Live < Boto::Endpoint
  get "/rooms/:id/live"
  param :id, Integer
  authorize { |principal, id:| Chat::Members.include?(id, principal[:sub]) }
  socket receives: { message: Chat::Msg }, sends: { message: Chat::Msg }

  def call(id:)
    room = subscribe("rooms:#{id}")
    access = subscribe("users:#{principal[:sub]}:access")

    connect(room, access) do |socket|
      socket.relay room
      Fiber.schedule { access.each { socket.close(reconnect: true) } }
      socket.each { |message| publish("rooms:#{id}", :message, { text: message.data.text }) }
    end
  end
end
```
{: data-file="apps/chat/src/endpoints/rooms/live.rb" }

Whoever removes the member publishes `publish("users:#{user_id}:access", :changed, {})`. Without this, the connection ends at `max_duration` (one hour by default), which you can shorten in `app.streams`.

### In production

- The ingress must pass the upgrade (`Upgrade` and `Connection`) and its idle timeout must be longer than the `heartbeat:` of `app.streams`.
- Boto answers WebSocket over HTTP/1.1.
- An idle connection takes 200 to 240 KiB (the `websocket` benchmark), so the 1,000 connections of the default take about 240 MiB per process.
- With several processes, use the Redis store of the `:pubsub`, as with SSE.

The [helpdesk example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/helpdesk) uses both: the messages of a ticket come over SSE, and who is typing goes over a WebSocket.
