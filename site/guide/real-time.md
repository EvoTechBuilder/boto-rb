---
title: Real time (SSE)
parent: Guide
lang: en
permalink: /guide/real-time/
nav_order: 8
---

# Real time (SSE)

How an endpoint sends events with server-sent events, the pub/sub that feeds them, and the limits and guarantees of the feature.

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
- WebSocket is left for later.

The [taskboard example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/taskboard) uses it: moving a card publishes on the board's channel, and `GET /boards/:id/events` streams it to every open window. The [helpdesk example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/helpdesk) serves its queue and each conversation from two processes in production, with the Redis store.
