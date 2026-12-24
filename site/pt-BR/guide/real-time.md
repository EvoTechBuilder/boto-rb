---
title: Tempo real (SSE e WebSocket)
parent: Guia
lang: pt-BR
permalink: /guide/real-time/
nav_order: 8
---

# Tempo real (SSE e WebSocket)

Como um endpoint envia eventos com server-sent events (SSE) ou conversa nos dois sentidos por um WebSocket, o pub/sub que os alimenta e os limites e garantias de cada um.

## Server-sent events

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

O [exemplo taskboard](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/taskboard) usa: mover um card publica no canal do quadro, e `GET /boards/:id/events` leva o evento a cada janela aberta. O [exemplo helpdesk](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/helpdesk) serve a fila e cada conversa a partir de dois processos em produção, com o store do Redis.

## WebSocket

Quando o cliente também manda mensagens na mesma conexão (um chat, um editor compartilhado), o endpoint declara um `socket` e devolve `connect`. Quando só o servidor fala, prefira o SSE: é HTTP comum, retoma com o `Last-Event-ID` e gasta metade da memória.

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

`receives` é o que o cliente pode mandar e `sends` é o que o servidor pode mandar, cada evento com o seu schema. Tudo antes do `connect` ainda é HTTP: um `not_found` no `call` responde um 404 em JSON. Um `GET` comum na rota também roda o `call`, antes do 426 que pede o upgrade, então deixe dentro do bloco o que altera estado. O endpoint é um `get`, e `socket` não combina com `returns`, `body`, `status` nem `events`.

- **`socket.each { |message| }`** entrega uma mensagem por vez, já validada, com `message.event`, `message.data` e `message.id`. Uma mensagem fora do schema nunca chega ao bloco: o cliente recebe um `boto.error` com os erros e a conexão continua.
- **`socket.relay(inscrição, after:)`** manda ao cliente, em segundo plano, o que chega no canal.
- **`socket.emit(evento, dado, id:)`** manda um evento.
- **`socket.close`** encerra a conexão; o fim do bloco também. `socket.close(reconnect: true)` a encerra e faz o cliente gerado conectar de novo. `socket.closed?` diz se ela acabou.
- **Inscrições:** as que o endpoint abre, antes do `connect` ou dentro do bloco, são fechadas junto com a conexão.
- **Laços:** um bloco que emite em laço sem esperar nada segura o reactor, e com ele os outros requests do processo. Espere entre os envios (uma inscrição, um `sleep`).

Na conexão, cada mensagem é um texto JSON: `{"event":"message","data":{"text":"hi"},"id":1}`, com `id` opcional. Mensagens binárias são recusadas.

### Configuração

```ruby
app.sockets origins: %w[https://painel.loja.com], max_message_size: 64 * 1024, messages_per_second: 50
```
{: data-file="apps/chat/config/app.rb" }

O heartbeat, a duração máxima, a fila e os limites de conexões vêm do `app.streams`, e sockets e streams SSE dividem as mesmas vagas. O heartbeat é um ping, que o navegador responde sozinho.

O `messages_per_second` freia o cliente: a mensagem que passa do limite espera o segundo seguinte, nenhuma se perde, e os envios do cliente esperam também. Só um excesso de frames (10 vezes o limite) fecha a conexão.

### Segurança

- **Origem:** o navegador não aplica CORS a um WebSocket e manda os cookies junto, então o `Origin` é sempre conferido, antes do `:auth`. Uma origem diferente da própria API recebe 403, a não ser que esteja em `origins:`. `"*"` é recusado no boot. Um cliente que não manda `Origin` (que não é navegador) passa.
- **Token:** o navegador não consegue mandar `Authorization` num WebSocket. O cliente gerado manda o token Bearer como subprotocolo (`boto.bearer.<token em base64url>`), e o Boto o entrega ao `:auth` como `Authorization`. Nunca ponha o token na query string, que acaba nos logs. O `:telemetry` não registra o subprotocolo; confira se o seu ingress também não registra o `Sec-WebSocket-Protocol`.
- **Permissão:** `authorize` e `rate_limit` valem na abertura da conexão. Uma permissão revogada dura até o `max_duration`, a não ser que você [derrube a conexão](#derrubar-quem-perdeu-o-acesso).
- **Em development**, um spa fala pelo proxy do Vite, que reescreve o `Origin`: um `origins:` errado só aparece sem o proxy.

### Códigos de fechamento

| Código | Quando | O cliente gerado |
|---|---|---|
| `1000` | o bloco terminou ou `socket.close` | para, `done` resolve |
| `1001` | shutdown, `max_duration`, um cliente que parou de responder ou `socket.close(reconnect: true)` | reconecta |
| `1002` | frame inválido | para, `done` rejeita |
| `1003` | mensagem binária | para, `done` rejeita |
| `1007` | texto que não é UTF-8 ou não é uma mensagem JSON | para, `done` rejeita |
| `1008` | mais de 10 frames por mensagem permitida pelo `messages_per_second` | para, `done` rejeita |
| `1009` | maior que `max_message_size` | para, `done` rejeita |
| `1011` | erro no bloco (a mensagem vai só para o log e para o monitor) | reconecta |
| `1013` | o cliente não lê e a fila dele encheu, ou o pub/sub caiu | reconecta |

### Cliente TypeScript

```ts
const live = chat.roomsLive.connect({ id: 7 }, {
  message: (message) => addMessage(message),
}, { onInvalid: ({ event, errors }) => showErrors(event, errors) });

live.send("message", { text: "hi" }); // false se a conexão não está aberta
live.done.catch(showError);           // recusa definitiva (401, 403, um código fatal)
live.stop();
```

O `send` é tipado por evento e não guarda mensagens enquanto a conexão está fora: ele devolve `false`. O [guia do frontend]({{ '/guide/spa/' | relative_url }}) traz os detalhes.

### Recarregar depois de uma reconexão

O que é publicado enquanto o cliente reconecta não chega a ele. O `onOpen` roda a cada conexão, inclusive a primeira, então carregue o estado ali com um `GET` comum:

```ts
const live = chat.roomsLive.connect({ id: 7 }, {
  message: (message) => addMessage(message),
}, { onOpen: () => chat.roomsShow({ id: 7 }).then(setRoom).catch(showError) });
```

Uma mensagem pode chegar pelo `GET` e também pelo socket: ignore a que você já tem, pelo id. Quando o cliente só escuta, o SSE retoma sozinho com o `Last-Event-ID`.

### Derrubar quem perdeu o acesso

O `authorize` só roda na abertura da conexão. Para aplicar na hora uma permissão revogada, publique num canal do usuário e feche com `reconnect: true`: o cliente conecta de novo, e desta vez o `authorize` responde o 403 que o para.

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

Quem remove o membro publica `publish("users:#{user_id}:access", :changed, {})`. Sem isso, a conexão acaba no `max_duration` (uma hora por padrão), que você pode encurtar no `app.streams`.

### Em produção

- O ingress precisa repassar o upgrade (`Upgrade` e `Connection`), e o timeout de inatividade dele tem de ser maior que o `heartbeat:` do `app.streams`.
- O Boto responde WebSocket em HTTP/1.1.
- Uma conexão parada gasta de 200 a 240 KiB (benchmark `websocket`), então as 1 000 conexões do padrão gastam cerca de 240 MiB por processo.
- Com vários processos, use o store Redis do `:pubsub`, como no SSE.

O [exemplo helpdesk](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/helpdesk) usa os dois: as mensagens de um chamado chegam por SSE, e quem está digitando vai por um WebSocket.
