---
title: Tempo real (SSE)
parent: Guia
lang: pt-BR
permalink: /guide/real-time/
nav_order: 8
---

# Tempo real (SSE)

Como um endpoint envia eventos com server-sent events, o pub/sub que os alimenta e os limites e garantias do recurso.

Um endpoint declara os eventos que manda e devolve um `stream`. O
`subscribe` vem antes do snapshot: o que for publicado entre os dois fica na
fila, e o `after:` descarta o que o snapshot já mostrou.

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

Qualquer endpoint, operation ou middleware do projeto publica no canal:

```ruby
publish("orders:#{order.id}", :status, order, id: order.version)
```

- **Peças:** `events.emit(evento, dado, id:)`, `events.forward(inscrição,
  after:)` (repassa o que chega, com heartbeat enquanto espera),
  `events.close(reconnect: false)` (manda `boto.end`) e `events.last_id` (o
  `Last-Event-ID` de quem reconectou). `events` não combina com `returns`,
  `body` nem `status`.
- **Pub/sub:** `plugin.use :pubsub` no `config/plugins.rb`. Sem `store:`, a
  fila fica em memória e serve a solution inteira num processo (dev, ou
  produção com um processo). Com vários processos, use
  `store: Boto::Redis::PubSubStore.new(url: -> { plugin.env.fetch("REDIS_URL") }, solution: "loja")`
  (gem `boto-rb-redis`); o `boto check` avisa. A lambda é lida no start do plugin,
  então o `boto check` e o `boto openapi` montam o app sem o `REDIS_URL`. `publish` dentro de
  `transaction` levanta erro: publique depois do commit. Nos testes, isole com
  `test_transaction` (veja [Banco de dados]({{ '/pt-BR/guide/database/' | relative_url }})), que deixa esse `publish` rodar.
- **Limites** (`config/app.rb`): `app.streams heartbeat: 15,
  max_duration: 3600, max_connections: 1_000, max_per_client: 20,
  queue_size: 100`. Acima deles, 503 ou 429 com `Retry-After`. Um cliente que
  não lê enche a fila e é desligado (`overflow`); ele reconecta com o
  `Last-Event-ID`.
- **Shutdown:** o drain recusa streams novos, fecha os abertos e corta, no
  prazo, os que não terminaram. O cliente reconecta noutro processo.
- **Cliente TypeScript:** cada operação com eventos ganha um `subscribe`
  tipado, que reconecta com backoff e para no `boto.end`.

  ```ts
  const sub = pedidos.ordersUpdates.subscribe({ id: 42 }, {
    status: (order) => setStatus(order.status),
    item: (item) => addItem(item),
  });
  sub.done.catch(showError); // 4xx: parou de vez
  sub.stop();
  ```

**Garantias e limitações:**

- Entrega no máximo uma vez: nem a memória nem o Redis Pub/Sub guardam
  eventos. Replay depois de uma queda é do projeto (o snapshot com `after:`).
- A autorização vale na abertura; uma permissão revogada dura até o
  `max_duration`.
- `max_connections` e `max_per_client` são por processo, não globais.
- O padrão de 1 000 conexões é provisório: o benchmark `sse` mede cerca de
  110 KiB por stream parado e o p99 de entrega cresce num canal com milhares
  de assinantes (veja `benchmarks/README.md`).
- WebSocket fica para depois.

O [exemplo taskboard](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/taskboard) usa: mover um card publica no canal do quadro, e `GET /boards/:id/events` leva o evento a cada janela aberta. O [exemplo helpdesk](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/helpdesk) serve a fila e cada conversa a partir de dois processos em produção, com o store do Redis.
