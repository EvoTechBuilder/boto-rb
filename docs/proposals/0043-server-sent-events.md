# 0043: tempo real com Server-Sent Events

Status: implementada (revista pela 0044)

## Problema

Um endpoint do Boto sempre responde JSON de uma vez: o `ResponseBuilder`
passa o retorno do `call` por `JSON.generate` e fecha a resposta. Não há como
manter a conexão aberta e mandar eventos (status de um pedido, notificações,
painéis ao vivo). Hoje o único caminho é um `Boto::Middleware` devolvendo um
corpo Rack em stream, e esse caminho perde tudo o que o endpoint dá: params
tipados, `authorize`, OpenAPI, o cliente TypeScript e a telemetria.

Faltam quatro peças:

- **Resposta em stream no endpoint.**
- **Um canal entre processos:** o evento nasce num request, ou num worker de
  outro serviço, e precisa chegar às conexões abertas em qualquer processo.
- **Encerramento no shutdown:** verificado na revisão (veja "Shutdown"): hoje
  um corpo em stream não entra no `RequestTracker`, o `Server#drain` termina
  dizendo que drenou e o processo fica preso até o corpo sair sozinho.
- **Cliente no frontend:** o `EventSource` do navegador não manda o header
  `Authorization`, então não serve para uma API com bearer ou JWT.

Esta proposta cobre só SSE (servidor para cliente). WebSocket fica fora (veja
"Fora de escopo").

## O que foi verificado

Tudo abaixo foi conferido no código do Boto ou das dependências instaladas
(Ruby 4.0.10, async 2.46.0, falcon 0.57.0, protocol-rack 0.23.0,
protocol-http1 0.41.1, redis-client 0.31.0), com scripts de prova fora do
repositório. O que não pôde ser conferido está em "Pontos em aberto".

| Fato | Como foi conferido |
| --- | --- |
| O protocol-rack trata como stream um corpo que responde a `call` e **não** responde a `each`; um corpo com `each` vira enumerável. | Código de `Protocol::Rack::Body.wrap`. |
| O corpo em stream roda numa fiber própria, diferente da fiber do `app.call`, e recebe um `Protocol::HTTP::Body::Stream`. | Prova com o `Boto::CLI::Server`. |
| Quando o cliente fecha, o corpo só descobre na escrita seguinte, com `Protocol::HTTP::RemoteError` ("Remote connection closed during flush!"); o `ensure` roda. Na prova, o erro veio três escritas depois do fechamento. | Prova. |
| O `Protocol::Rack::Body::Streaming#close` chama o `close` do corpo, se ele tiver. | Código do protocol-rack. |
| Nenhuma camada do Boto (plugins, middlewares, gateway, telemetria) troca ou percorre o corpo da resposta; o gateway em development chama os apps no mesmo processo (`Rack::URLMap`). | Busca no código das gems. |
| O `Server#drain` atual devolve `true` na hora com um stream aberto (o stream não está no `RequestTracker`), e o `stop_servers` não interrompe o corpo: na prova, o corpo seguiu escrevendo até o processo ser morto. | Prova. |
| `Thread::Queue#pop` dentro do reactor do Async suspende só a fiber: 20 000 fibers esperando com 1 thread no processo, outras fibers rodando enquanto isso. | Prova. |
| `pop(timeout:)` devolve `nil` no prazo sem travar o reactor; `close` acorda quem espera (devolve `nil`); um push de outra thread acorda a fiber; `SizedQueue#push(x, true)` cheio levanta `ThreadError`. | Prova. |
| O `redis-client` entrega a conexão ao `pubsub` e tira do cliente; `PubSub#next_event(timeout)` devolve `nil` no prazo e levanta `ConnectionError` sem conexão; o comentário do próprio gem diz "PubSub can't just reconnect". | Código do redis-client. |
| `Schema.serialize` aceita Hash e lê a chave pelo nome em símbolo ou pela chave em string. | `Boto::Schema.__boto_read_output`. |
| O agente do `:telemetry` mede o tempo do `app.call`; para um stream, isso é o tempo até os headers. | `Boto::Telemetry::Agent#request`. |
| O principal autenticado fica em `env["boto.principal"]`; o `Guard` do `authorize` roda antes do `call`. | `Boto::Endpoint`, `App::Guard`. |
| O cliente TypeScript gerado já tem `createClient({ headers })`, `traceHeaders()`, `recordCall()` e `BotoApiError`. | `Frontend::TypeScriptClient`. |

## API pública

### Endpoint

```ruby
# apps/pedidos/endpoints/orders/updates.rb
class Pedidos::Orders::Updates < Boto::Endpoint
  get "/orders/:id/updates"
  param :id, Integer
  events status: OrderStatusSchema, item: OrderItemSchema
  authorize { |user, id:| Orders.owner?(id, user) }

  def call(id:)
    updates = subscribe "orders:#{id}"     # 1. inscreve primeiro (Redis fora: 503 em JSON)
    order = Orders.find(id) or not_found   # 2. snapshot depois (404 em JSON; a inscrição é fechada)

    stream(updates) do |events|
      events.emit :status, order, id: order.version
      events.forward updates, after: order.version   # 3. ao vivo, sem repetir o que o snapshot já tem
    end
  end
end
```

- **`events nome: Schema, ...`** declara o endpoint como SSE e o contrato de
  cada evento. Não combina com `returns` nem com `body` (erro no boot). Nomes
  seguem `/\A[a-z][a-z0-9_]*\z/`; o prefixo `boto` é reservado.
- **`subscribe(canal)`** (endpoint, antes ou dentro do `stream`) abre uma
  `Boto::PubSub::Subscription`. A partir daí, tudo o que for publicado no
  canal fica guardado na fila dela, até alguém consumir. Ela só volta depois
  que a inscrição está ativa (no Redis, depois da confirmação do `SUBSCRIBE`).
- **`stream(*inscrições) { |events| ... }`** devolve a resposta em stream. As
  inscrições passadas passam a pertencer ao stream e fecham com ele. Uma
  inscrição aberta no `call` e não passada ao `stream` é fechada pelo App
  quando o `call` termina, inclusive com exceção (`not_found` depois do
  `subscribe` não deixa inscrição pendurada).
- **Tudo antes do `stream`** é um request normal: `not_found`,
  `unauthorized`, erro de params e falha do `subscribe` respondem em JSON, com
  o status certo. Um endpoint com `events` que não devolve um `stream` é erro
  (500 com `OutputError`).
- **O bloco roda uma vez por conexão**, não em loop. Quando ele termina, a
  conexão fecha (veja "Fim do stream").

### `events` (dentro do bloco)

| Método | O que faz |
| --- | --- |
| `emit(nome, dado, id: nil)` | Serializa o dado pelo schema do evento e escreve. Nome não declarado levanta `ArgumentError`. |
| `forward(inscrição, after: nil)` | Espera mensagens da inscrição e emite cada uma (`emit(m.event, m.data, id: m.id)`), até a conexão acabar. Escreve o heartbeat enquanto espera. Com `after:` inteiro, pula mensagens com `id` inteiro menor ou igual. |
| `last_id` | O `Last-Event-ID` que o cliente mandou ao reconectar, já validado, ou `nil`. |
| `closed?` | A conexão acabou (cliente saiu, drain, `max_duration`, fila cheia). |

Para transformar ou filtrar, o projeto consome a inscrição ele mesmo, sem
variante com bloco no `forward`:

```ruby
stream(updates) do |events|
  updates.each do |message|                       # bloqueia a fiber; heartbeat enquanto espera
    next unless message.event == :item
    events.emit :item, enrich(message.data), id: message.id
  end
end
```

Cada responsabilidade fica numa peça: `subscribe` inscreve, a
`Subscription` (`each`, `close`) consome e encerra, o `emit` serializa e
escreve, e o `forward` é só o atalho para o caso comum.

Sem canal, o loop é do projeto, e o `sleep` cede a vez no fiber scheduler:

```ruby
stream do |events|
  until events.closed?
    events.emit :status, Orders.find(id)
    sleep 5
  end
end
```

Num loop assim, não há heartbeat: o próprio `emit` faz esse papel, e a
desconexão é descoberta no `emit` seguinte.

### Publicar

```ruby
# apps/pedidos/operations/orders/ship.rb
class Pedidos::Orders::Ship < Boto::Operation
  def call(id:)
    order = Orders.ship(id)                                   # commit antes
    publish "orders:#{id}", :status, order, id: order.version
    success(order)
  end
end
```

- `publish(canal, evento, dado, id: nil)` existe em endpoint, operation e
  middleware, como o `concurrently`.
- O dado vira JSON no `publish`, no store em memória também, para o dev se
  comportar como o Redis: Hash, Array, primitivos ou `Boto::Model`. Quem
  recebe serializa de novo pelo schema do evento, então campo não declarado
  nunca chega ao cliente.
- **Dentro de `transaction` é erro**, como o `concurrently`: um evento de uma
  transação que depois volta atrás chegaria ao cliente. Publica-se depois do
  commit.

### Garantias de entrega

| O quê | Garantia |
| --- | --- |
| Mensagem ao vivo | **No máximo uma vez** por inscrição. Quem não está inscrito na hora não recebe; o Redis Pub/Sub não guarda nem repete mensagens. |
| Ordem | Na mesma inscrição, a ordem em que o store entregou: no store em memória, a ordem dos `publish` no processo; no Redis, a ordem em que o Redis recebeu as publicações do canal. Sem ordem entre canais nem entre publicadores em processos diferentes além da chegada ao Redis. |
| Snapshot e ao vivo | **Sem janela de perda** quando o endpoint inscreve antes de ler o snapshot (o padrão acima). Pode haver **duplicata**: uma mensagem publicada entre a inscrição e a leitura aparece no snapshot e na fila. Com `id` inteiro e `after:`, a duplicata é descartada. |
| Reconexão | O cliente reconecta com `Last-Event-ID`; o replay é do projeto (veja "Last-Event-ID"). Sem replay, o projeto manda o snapshot de novo. |
| Exatamente uma vez | **Não existe.** Handlers do cliente precisam aceitar um evento repetido. |

### Last-Event-ID

- **Formato:** string opaca no fio, como o SSE define. O Boto **nunca gera
  ids**: quem dá o `id:` é o projeto, no `emit` ou no `publish`. Aceita
  `Integer` ou `String`; no fio vira string.
- **Validação:** `id` com CR, LF ou NUL, ou com mais de 256 bytes, levanta
  `ArgumentError` no `emit`/`publish` (bug do projeto). No request, um
  `Last-Event-ID` inválido vira `last_id == nil`, como se não viesse (o
  cliente pode mandar qualquer coisa; não é erro dele).
- **Ordenação:** o Boto só compara ids no `after:` e só quando os dois são
  inteiros (um `last_id` só de dígitos chega como `Integer`). Qualquer outra
  ordem é do projeto.
- **Replay sem lacuna**, quando o projeto guarda o histórico:

  ```ruby
  def call(id:)
    updates = subscribe "orders:#{id}"
    order = Orders.find(id) or not_found

    stream(updates) do |events|
      cursor = events.last_id
      missed = cursor.is_a?(Integer) && OrderEvents.since(id, cursor)
      if missed                                      # histórico disponível: só o que faltou
        missed.each { |e| events.emit e.name, e.data, id: e.seq }
        cursor = missed.last&.seq || cursor
      else                                           # sem cursor, cursor inválido ou histórico já apagado
        events.emit :status, order, id: order.version
        cursor = order.version
      end
      events.forward updates, after: cursor
    end
  end
  ```

  `OrderEvents.since` devolve `nil` quando o cursor é mais antigo que o
  histórico guardado; aí o endpoint cai no snapshot. Um cursor desconhecido
  (mais novo que tudo, de outro pedido) cai no mesmo caminho.

### Fim do stream

Depois dos headers, a resposta já não pode virar um JSON de erro. O contrato
com o cliente é:

| Como termina | O que o servidor faz | O cliente gerado |
| --- | --- | --- |
| O bloco termina normalmente | Escreve `event: boto.end` e fecha. | Não reconecta; `done` resolve. |
| Qualquer outro motivo (erro, drain, `max_duration`, fila cheia, queda do canal) | Fecha sem `boto.end`. | Reconecta com `Last-Event-ID`, com espera crescente. |
| Erro antes dos headers | Status HTTP e JSON (`application/problem+json`), como qualquer endpoint. | 4xx (fora 408 e 429): não reconecta, `done` rejeita com `BotoApiError`. 408, 429 e 5xx: reconecta, respeitando `Retry-After`. |

O nome `boto.end` é reservado: `events` recusa nomes que começam com `boto`.

### Erros depois que o stream começou

| Situação | Encerra? | Registro | Métrica |
| --- | --- | --- | --- |
| Cliente desconecta (`Protocol::HTTP::RemoteError`, `EPIPE`, `IOError` na escrita) | Sim, sem log de erro | — | `closed{reason: client}` |
| Exceção no bloco (`StandardError`) | Sim | Uma linha de erro com classe, mensagem e backtrace, pelo mesmo log do App, com a rota | `closed{reason: error}` |
| Erro de serialização de um evento (`OutputError`) | Sim (é bug; pular o evento esconderia o defeito) | Como exceção no bloco | `closed{reason: error}` e `serialization_failures` |
| `max_duration` vencido | Sim | — | `closed{reason: max_duration}` |
| Drain (shutdown) | Sim | — | `closed{reason: shutdown}` |
| Fila da inscrição cheia | Sim | Aviso, sem dado | `closed{reason: overflow}` |
| Queda do Redis | Sim, em todas as inscrições do processo | Uma linha por queda, sem a URL | `closed{reason: pubsub}`, `pubsub_disconnects` |
| `Async::Cancel` e outras `Exception` | Propaga; o `ensure` limpa | — | `closed{reason: shutdown}` |

- Nenhuma exceção vira evento SSE. O cliente só vê o fim da conexão, sem
  detalhe interno.
- O motivo do fechamento não vai ao cliente; a decisão de reconectar depende
  só de ter recebido `boto.end` ou não.

### Canal: plugin `:pubsub`

```ruby
# apps/pedidos/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :pubsub                                   # em memória: um processo
end

# apps/pedidos/config/environments/production/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :pubsub, store: Boto::Redis::PubSubStore.new(url: -> { ENV["REDIS_URL"] })
end
```

- **Memória (padrão, core):** em development a solution roda num processo só,
  e todos os projetos dividem o mesmo store, criado no boot da solution. Um
  `publish` no `pedidos` chega a um stream no `notificacoes`.
- **Redis (`boto-rb-redis`):** veja "Redis".
- **Sem o `:pubsub`**, `subscribe` e `publish` levantam
  `Boto::PubSub::NotConfigured`, com a mensagem dizendo onde ligar. O `emit`
  funciona sem ele.
- O plugin não é middleware: só ciclo de vida (`start`, `drain`, `stop`),
  como o `:database`. O store é aberto no `start` de cada worker, nunca antes
  do fork.
- A interface do store (`subscribe(canal) -> Subscription`, `publish`,
  `drain`, `stop`) não sabe de SSE: um transporte futuro (WebSocket) pode usar
  o mesmo store sem mudar o core.

### Limites: `config/app.rb`

```ruby
Boto.configure do |app|
  app.streams heartbeat: 15, max_duration: 3600, max_connections: 1_000,
              max_per_client: 20, queue_size: 100
end
```

| Opção | Padrão | O que faz |
| --- | --- | --- |
| `heartbeat:` | 15 s | Comentário `:` enquanto o stream espera numa inscrição, para proxies não fecharem a conexão parada e para descobrir um cliente que foi embora. |
| `max_duration:` | 3600 s | Fecha a conexão; o cliente reconecta e passa pelo `:auth` e pelo `authorize` de novo. |
| `max_connections:` | 1 000 **por processo** | Acima disso, 503 em JSON com `Retry-After`. Não é um limite global: com N processos e M réplicas, o total é N × M × o valor. |
| `max_per_client:` | 20 **por processo** | Streams abertos ao mesmo tempo por cliente: o principal autenticado (`env["boto.principal"]`) ou, sem auth, o IP do `Boto::ClientIp`. Acima disso, 429. |
| `queue_size:` | 100 mensagens | Fila de cada inscrição. Cheia, o stream fecha (o publicador nunca espera). |

- O `max_connections` caiu de 10 000 para 1 000 por padrão: 10 000 não foi
  medido. O valor final sai do benchmark `sse` (veja "Benchmarks"), e o padrão
  é revisto nele.
- O `retry:` que o servidor manda ao abrir é fixo (3 s): é a base da espera do
  cliente gerado.

### Cliente TypeScript (spa)

```ts
import { createClient } from "./api/pedidos";

const pedidos = createClient({ headers: async () => ({ Authorization: `Bearer ${await auth.token()}` }) });

const sub = pedidos.ordersUpdates.subscribe(
  { id: 42 },
  {
    status: (order, { id }) => setStatus(order.status),   // order: OrderStatus, tipado
    item: (item) => addItem(item),
  },
  { onOpen: () => setLive(true), onReconnect: (attempt) => setLive(false) },
);

sub.done.catch((error) => showError(error));   // 4xx: parou de vez
// ao desmontar o componente
sub.stop();
```

**Contrato:**

```ts
interface SubscribeOptions {
  signal?: AbortSignal;          // abortar = stop()
  lastEventId?: string;          // retomar de um cursor guardado
  onOpen?: () => void;
  onReconnect?: (attempt: number, delayMs: number) => void;
}

interface Subscription {
  stop(): void;                  // idempotente; nenhum handler roda depois dele
  readonly lastEventId: string | undefined;
  readonly done: Promise<void>;  // resolve com stop() ou boto.end; rejeita com BotoApiError num 4xx fatal
}
```

- **Headers:** o `createClient` passa a aceitar `headers` como objeto (como
  hoje) ou função, síncrona ou assíncrona. A função roda a cada conexão, então
  uma reconexão usa o token renovado. Acréscimo compatível.
- **Transporte:** `fetch` com `ReadableStream`, `Accept: text/event-stream`,
  `Last-Event-ID` quando houver, `traceparent` do `traceHeaders()` e
  `recordCall()` com o status e o tempo até os headers.
- **Parser** (no `src/api/boto/events.ts` gerado), pelas regras do SSE da
  especificação HTML:
  - `TextDecoder` em modo `stream: true`, então um caractere UTF-8 partido
    entre chunks não quebra;
  - um buffer de texto: o evento só sai na linha em branco, então um evento
    partido em vários chunks e vários eventos no mesmo chunk funcionam;
  - fim de linha `\n`, `\r\n` ou `\r`; BOM no início é ignorado;
  - linhas `:` (heartbeat) ignoradas; campo sem `:` vale com valor vazio; um
    espaço depois do `:` é removido;
  - `data:` em várias linhas junta com `\n`; `id` com NUL é ignorado; `retry`
    só com dígitos;
  - o `lastEventId` muda quando um evento é despachado com `id`.
- **Reconexão:** espera = base (o `retry:` do servidor, 3 s) × 2^tentativa,
  limitada a 30 s, com jitter total (aleatório entre 0 e o valor); volta à
  base depois de uma conexão que recebeu dados. `Retry-After` de um 503 ou 429
  vence o cálculo.
- **Parar:** `stop()` aborta o `fetch` pelo `AbortController`, cancela o
  leitor, limpa o timer de reconexão e marca a inscrição como fechada; um
  chunk que chegue depois é descartado.
- **Evento desconhecido** (servidor mais novo que o cliente): ignorado.

### OpenAPI

A resposta 200 do endpoint fica com `content-type: text/event-stream`, um
`oneOf` com os schemas dos eventos e a extensão `x-boto-events` (nome ->
schema), que o gerador do cliente lê. Ficam declarados também 429 e 503 (os
limites).

## Segurança de conexões longas

**A garantia:** o `:auth` e o `authorize` rodam **na abertura**. Depois, a
conexão segue com a permissão que tinha ao abrir, por no máximo
`max_duration`. Uma permissão revogada continua valendo para streams já
abertos até eles fecharem (fim do bloco, `max_duration`, drain, queda) e
reconectarem.

- **Token que vence antes do `max_duration`:** o stream continua até o
  `max_duration`. Quem precisa de um limite menor reduz o `max_duration` até a
  vida do token. O cliente gerado chama `headers()` a cada reconexão, então
  pega o token renovado.
- **Revogação ativa pelo próprio projeto:** dá para publicar o aviso no
  mesmo canal do stream (um evento de controle que o bloco trata com
  `subscription.each` e encerra o bloco ao receber). Um canal de controle
  separado pediria consumir duas inscrições na mesma fiber, o que esta
  proposta não faz (veja "Pontos em aberto"). Fora disso, o caminho é um
  `max_duration` curto.
- **Revogação pelo Boto (futuro):** o `Stream::Registry` já sabe o principal
  de cada stream (por causa do `max_per_client`); fechar por principal
  (`app.streams_for(principal).each(&:close)`) fica para uma proposta
  própria, porque em produção precisaria atravessar processos.
- **Abertura:** `:auth`, `authorize` e `rate_limit` do endpoint rodam como em
  qualquer request. O `rate_limit` conta aberturas (reconexões em loop
  inclusive); o `max_per_client` conta conexões abertas ao mesmo tempo. Os
  dois são por processo no store em memória; com o store Redis do
  `:rate_limit`, as aberturas contam entre processos. Um limite global de
  conexões abertas por usuário fica de fora.
- **O token vai no header** (por isso `fetch` e não `EventSource`), nunca na
  query string, onde vazaria em logs e no histórico.
- **Quem escolhe o canal é o endpoint**, a partir de params validados e
  depois do `authorize`. Não existe endpoint genérico de assinatura.
- **Contrato:** todo evento passa pelo schema, inclusive os que chegam pelo
  canal, então campo interno publicado por engano não sai.
- **Injeção no formato SSE:** nome do evento validado no boot, `id` validado
  (sem CR, LF, NUL), dado em JSON (o `JSON.generate` nunca escreve quebra de
  linha crua).
- **Canal no Redis:** prefixado pela solution, para duas solutions no mesmo
  Redis não lerem os eventos uma da outra. O nome do canal nunca vai a log nem
  a métrica (pode ter id de cliente).
- **Headers:** `cache-control: no-cache`, `x-accel-buffering: no` (proxies
  como o nginx não seguram o stream) e sem `content-length`.

## Concorrência

- **Uma fiber por conexão,** a do corpo em stream (criada pelo Falcon). Ela
  fica parada no `pop` da fila da inscrição; não há thread por conexão.
- **Fila:** `Thread::Queue` por inscrição, verificada no reactor do Async:
  suspende só a fiber, `pop(timeout:)` serve para o heartbeat (`nil` no
  prazo; `closed?` separa prazo de fechamento) e `close` acorda quem espera.
  O tamanho é controlado pelo store (`size >= queue_size` fecha a inscrição),
  não pelo `SizedQueue`, para o publicador nunca bloquear. O core continua
  sem depender do Async.
- **Publicar no store em memória:** percorre os assinantes do canal e faz um
  push em cada fila, na fiber de quem publica. Um `Mutex` protege o mapa de
  canais (o `Mutex` também cede a vez no fiber scheduler).
- **Limitação conhecida:** acordar muitas fibers custa. Numa prova
  exploratória (não é benchmark, máquina de desenvolvimento, sem escrita no
  socket), acordar 20 000 fibers paradas levou cerca de 1,6 s. Um canal com
  milhares de assinantes num processo tem latência de entrega proporcional a
  isso; o benchmark `sse` mede.

## Redis

Fica na `boto-rb-redis`, como `Boto::Redis::PubSubStore`.

- **Uma conexão de assinatura por processo,** aberta no `start` do plugin.
  Uma fiber leitora faz `next_event(timeout)` e distribui cada mensagem às
  filas locais do canal. Publicar usa o pool comum do `redis-client`, separado
  da conexão de assinatura.
- **`SUBSCRIBE` sob demanda:** no primeiro assinante local de um canal;
  `UNSUBSCRIBE` quando o último sai. O `subscribe` do endpoint só volta depois
  da confirmação do Redis; se o canal já está assinado no processo, volta na
  hora.
- **Prefixo:** `boto:pubsub:<solution>:` antes do canal.
- **Redis indisponível ao abrir:** `subscribe` falha logo, e o endpoint
  responde 503 em JSON com `Retry-After`, antes dos headers. Escolha: falhar
  rápido em vez de segurar a conexão esperando a volta, porque uma conexão
  parada sem inscrição perderia eventos sem ninguém saber.
- **Queda com streams abertos:** o `PubSub` do `redis-client` não reconecta
  sozinho. O store fecha **todas** as inscrições do processo (os streams
  fecham sem `boto.end`, e os clientes reconectam e pegam o snapshot de novo,
  em vez de ficarem abertos perdendo mensagens em silêncio). Depois, o store
  reconecta com espera crescente e assina de novo os canais que voltarem a
  ter assinante. Enquanto estiver fora, `subscribe` responde 503.
- **Mensagens publicadas durante a queda:** perdidas. O Redis Pub/Sub não tem
  persistência nem replay.
- **Publicar com o Redis fora:** `publish` levanta
  `Boto::PubSub::Unavailable`. A operation já fez o commit; o projeto decide
  se trata. (`on_publish_error: :log` fica como opção para quem prefere
  só contar a falha; veja "Decisões para aprovar".)
- **Shutdown:** no `drain`, para de aceitar inscrições; no `stop`, dá
  `UNSUBSCRIBE` em tudo, para a fiber leitora e fecha a conexão e o pool.

## Shutdown

O caminho real hoje é `ServiceLoop` -> `Server#drain(delay:, timeout:)`:
`app.drain!` em cada app, pausa de `drain_delay`, fecha os listeners, espera
os requests do `RequestTracker` até o `shutdown_timeout`, corta os que
sobraram e para as tasks do servidor. A proposta encaixa assim:

1. **Novos streams:** o `app.drain!` (que já é chamado primeiro) marca o
   `Stream::Registry` como drenando; um stream novo responde 503 em JSON com
   `Retry-After`, antes dos headers.
2. **Streams abertos:** o mesmo `drain!` fecha cada stream: marca o writer
   como fechado (o próximo `emit` levanta um erro interno de fechamento, que
   termina o bloco) e fecha as filas das inscrições (o `pop` acorda com
   `nil`, e o `forward`/`each` termina).
3. **Fibers suspensas:** acordam pelo `close` da fila. Um bloco parado em
   outra coisa (um `sleep` longo do projeto, uma consulta lenta) só percebe ao
   voltar. Para esses, o `Server#drain` passa a esperar também o
   `Stream::Registry` esvaziar, no mesmo `shutdown_timeout`, e depois corta as
   fibers que sobraram com o mesmo mecanismo do `RequestTracker`
   (`Fiber.scheduler.raise(fiber, Async::Cancel)`). O `Registry` guarda a
   fiber de cada stream para isso.
4. **Inscrições:** fecham no `ensure` do corpo; o store em memória tira a
   fila do canal; o Redis dá `UNSUBSCRIBE` quando o canal fica sem
   assinante, e o `stop` do plugin fecha o resto.
5. **Sem vazamento:** o `Stream` libera tudo num `close` idempotente,
   chamado pelo `ensure` do corpo, pelo `close` do Falcon (corpo nunca
   iniciado) e pelo App num HEAD (o App troca o corpo por `[]`).
6. **Cliente:** vê a conexão terminar sem `boto.end` e reconecta com jitter,
   noutro processo ou réplica.

O `shutdown_timeout` continua sendo o teto total: o drain dos streams não
soma tempo a ele.

## Estrutura

**`boto-rb` (core):**

| Arquivo | Conteúdo |
| --- | --- |
| `endpoint/endpoint/dsl/events.rb` | `Endpoint::Dsl::Events`: `events`, validado no boot. |
| `http/stream.rb` | `Boto::Stream`: o que `stream {}` devolve; corpo Rack 3 com `call(stream)` e `close`, sem `each`. |
| `http/stream/writer.rb` | `Stream::Writer`: o `events` do bloco (`emit`, `forward`, `last_id`, `closed?`), o formato SSE e o heartbeat. |
| `http/stream/registry.rb` | `Stream::Registry`: streams abertos do App, `max_connections`, `max_per_client`, drain e as fibers para o corte. |
| `http/stream/last_event_id.rb` | Lê e valida o `Last-Event-ID`. |
| `pub_sub.rb` | `Boto::PubSub`: a interface do store, `publish`, `NotConfigured`, `Unavailable`. |
| `pub_sub/subscription.rb` | `Subscription`: fila, `each`, `close`, motivo do fechamento. |
| `pub_sub/message.rb` | `Message = Data.define(:event, :data, :id)`. |
| `pub_sub/memory_store.rb` | Store em memória, um por processo. |
| `plugins/pub_sub.rb` | Plugin `:pubsub` (só ciclo de vida). |
| `configuration/streams.rb` | `app.streams`. |
| `http/app.rb`, `http/app/response_builder.rb` | `Boto::Stream` vira a tripla com os headers SSE; inscrições não adotadas fecham no fim do `call`; HEAD fecha o stream. |
| `openapi/operation.rb` | `text/event-stream`, `x-boto-events`, 429 e 503. |

**`boto-rb-redis`:** `redis/pub_sub_store.rb` (`Boto::Redis::PubSubStore`).

**`boto-rb-cli`:**

- `server.rb`: o `drain` espera e corta os streams do `Registry` além dos
  requests.
- `frontend/type_script_operation.rb`: `subscribe` para operação com eventos.
- `frontend/type_script_client.rb`: `headers` também como função.
- `frontend/type_script_events.rb`: o `src/api/boto/events.ts`.
- `warnings/`: o `boto check` avisa sobre endpoint com `events` num projeto
  sem `:pubsub` e sobre `:pubsub` em memória em produção com mais de um
  processo.

**`boto-rb-telemetry`:** as métricas da seção "Telemetria".

**`boto-rb-gateway`:** nada em produção (quem roteia é o ingress). Em
development, o stream passa pelo gateway sem mudança; o painel mostra as
métricas novas na rota.

## Telemetria

- **Latência da rota:** o agente já mede o `app.call`; para um stream, isso é
  o tempo até os headers (inscrição e snapshot incluídos). Esse é o valor que
  entra nos percentis da rota; a duração da conexão nunca entra.

| Métrica | Tipo | Dimensão |
| --- | --- | --- |
| `streams_open` | gauge | processo |
| `streams_opened` | contador | rota |
| `streams_resumed` (abriu com `Last-Event-ID`: a taxa de reconexão vista pelo servidor) | contador | rota |
| `streams_rejected` | contador | rota × motivo (`max_connections`, `max_per_client`, `draining`, `pubsub`) |
| `streams_closed` | contador | rota × motivo (`end`, `client`, `max_duration`, `shutdown`, `overflow`, `error`, `pubsub`) |
| `stream_duration` | histograma | rota |
| `stream_events_sent` | contador | rota |
| `stream_serialization_failures` | contador | rota |
| `pubsub_published`, `pubsub_publish_failures` | contador | processo |
| `pubsub_subscriptions` | gauge | processo |
| `pubsub_disconnects`, `pubsub_reconnects` | contador | processo |

- Sem canal, principal, id de evento ou IP como dimensão: a cardinalidade fica
  em rotas × motivos fixos.
- Falha de escrita é o cliente indo embora (`closed{client}`), não erro.

## Fase do roadmap

Fase 3, antes do template `web`: o Turbo Streams do Hotwire pode usar o mesmo
`stream` e o mesmo `:pubsub` depois.

## Performance

- **Boot:** `events` compila os serializadores de cada evento, como o
  `returns`.
- **Request comum:** nenhuma alocação a mais. O `ResponseBuilder` só olha se
  o resultado é um `Boto::Stream` quando a entrada declarou `events`; o
  fechamento de inscrições não adotadas só existe nessas entradas.
- **Por conexão** (o benchmark mede cada um): a fiber do corpo e sua pilha
  (o maior custo), a entrada no `Registry`, a `Subscription` e sua fila, o
  registro no mapa de canais do store, o buffer de escrita do
  protocol-http1 e os objetos do request. O heartbeat não cria timer: é o
  prazo do `pop`.
- **Por evento:** uma serialização pelo schema e uma escrita por conexão; no
  Redis, a mensagem chega uma vez por processo e é repartida às filas locais.
- **Cliente lento:** a fila tem limite; cheia, a conexão fecha em vez de a
  memória crescer.

## Benchmarks

Os cenários atuais continuam, e `hello` e `db` não podem regredir (o limite
de sempre: 5% em req/s ou p99, ou qualquer alocação a mais por request).

Cenário novo `sse`, sem resultado prometido: o que sair é o que vai para o
README.

| Medida | Como |
| --- | --- |
| Memória por conexão | RSS com 0, 1 000, 5 000 e 10 000 streams abertos e parados, dividido pelo número. |
| Conexões simultâneas | Abrir até o `max_connections` e confirmar o 503 depois dele; anotar onde a latência do heartbeat passa de 1 s. |
| Eventos por segundo | Um publicador, N assinantes num canal; e N canais com um assinante cada. |
| Latência publicação → entrega | p50 e p99 entre o `publish` e a leitura no cliente, com 1, 100 e 1 000 assinantes por canal. |
| CPU | Uso de CPU por processo com 1 000 e 10 000 streams parados (só heartbeat) e com eventos. |
| Vários processos | O mesmo com `--processes 4` e o store Redis. |
| Consumidor lento | Um cliente que não lê: a fila enche, a conexão fecha e os outros não atrasam. |
| Recuperação do Redis | Derrubar e subir o Redis: tempo até as inscrições voltarem e streams fechados. |

**Critérios para aprovar a implementação:**

- `hello` e `db` sem regressão.
- Memória por conexão parada medida e documentada; o padrão do
  `max_connections` ajustado para um valor que o benchmark mostre com p99 do
  heartbeat abaixo de 1 s.
- Um consumidor lento não aumenta a latência dos outros.
- Depois da queda do Redis, nenhum stream fica aberto sem inscrição.

## Compatibilidade

- Só acréscimos: `events`, `subscribe`, `stream`, `publish`, `:pubsub`,
  `app.streams`, `Boto::Redis::PubSubStore`, `subscribe` no cliente gerado e
  `headers` como função no `createClient`. Minor.
- O `Server#drain` passa a esperar também os streams; sem streams, o
  comportamento não muda.
- O cliente gerado de um spa só muda nas APIs com endpoints de eventos (e no
  tipo do `headers`); o `boto client --check` aponta.
- CHANGELOG em "Added".

## Testes planejados

Os testes conferem comportamento (o que chega ao cliente, o que fica aberto
na memória), não chamadas de método.

**Consistência:**

- **Snapshot e inscrição:** com um store que publica no meio da leitura do
  snapshot (o teste injeta a publicação entre o `subscribe` e o `find`), o
  evento chega ao cliente; com `after:`, a duplicata não chega.
- **Eventos durante a abertura:** publicações entre o `subscribe` e o
  primeiro `emit` ficam na fila e saem na ordem.
- **Inscrição pendurada:** `not_found` depois do `subscribe` fecha a
  inscrição (o store fica sem assinante).

**Concorrência:**

- **Fiber scheduler:** com o Async, uma fiber parada no `forward` não
  impede outras de rodar; o heartbeat sai no prazo; o `close` da fila acorda
  o `forward`. Na matriz da CI (3.4 e 4.0, YJIT ligado e desligado).
- **Milhares de conexões:** 5 000 streams no mesmo processo recebem um evento
  publicado e terminam no drain, sem fiber sobrando.

**Erros depois dos headers:**

- Exceção no bloco: conexão fecha, uma linha de log, nada do erro no corpo,
  `closed{error}`.
- Erro de serialização: o mesmo, mais `serialization_failures`.
- Cliente desconecta: o bloco termina pelo heartbeat, sem log de erro.
- `max_duration`: fecha sem `boto.end`.
- Bloco que termina: `boto.end` no corpo.

**Redis** (contra um Redis real, pulados sem ele, como os do `rate_limit`):

- Indisponível ao abrir: 503 em JSON, sem headers SSE.
- Queda com streams abertos: todos fecham sem `boto.end`; depois da volta, uma
  nova inscrição funciona e o canal é assinado de novo.
- Entre dois processos: publicar num, receber no outro.
- Prefixo: duas solutions no mesmo Redis não se veem.
- `stop`: nenhuma inscrição ou conexão aberta.

**Limites:**

- Fila cheia com cliente lento: aquele stream fecha (`overflow`), os outros
  seguem recebendo.
- `max_connections` e `max_per_client`: 503 e 429 em JSON.

**Last-Event-ID:**

- Reconexão com id inteiro: `last_id` chega como `Integer`; replay sem lacuna
  e sem duplicata com `after:`.
- Id inválido (CR, LF, NUL, mais de 256 bytes): `last_id == nil`.
- `id` inválido no `emit`/`publish`: `ArgumentError`.

**Segurança:**

- Revogação: com o `authorize` passando a negar, o stream aberto segue até
  o `max_duration` e a reconexão recebe 403 (a garantia documentada).
- Token vencido: a reconexão depois do `max_duration` recebe 401.
- Nome de evento com `boto` no início: erro no boot.

**Shutdown:**

- Drain com streams parados no `forward`: todos fecham, o `Server#drain`
  volta antes do `shutdown_timeout`, o processo termina (a prova da revisão
  mostrou que hoje ele não termina).
- Stream parado num `sleep` longo: cortado no fim do `shutdown_timeout`.
- Stream novo durante o drain: 503.

**HTTP:**

- Erro antes do `stream`: JSON com status; headers SSE no stream; HEAD não
  abre o stream nem deixa inscrição.
- Integração no Falcon com o `boto run`; pelo gateway em development; pelo
  proxy do Vite no spa.
- Sem regressão: a suíte atual e o benchmark `hello`/`db`.

**Cliente TypeScript** (golden, `tsc --strict` e testes do parser e da
reconexão num runtime JS):

- Parser: evento partido em todos os pontos possíveis entre chunks, vários
  eventos num chunk, caractere UTF-8 partido, `\r\n` e `\r`, BOM, comentários,
  `data` em várias linhas, `id` com NUL, `retry` inválido.
- `lastEventId` atualizado só no despacho com `id`.
- Reconexão: 5xx e erro de rede reconectam; 4xx para e rejeita `done`; 429 e
  503 respeitam `Retry-After`; espera crescente com jitter dentro dos limites
  (com `Math.random` e relógio falsos); `boto.end` não reconecta.
- `stop()` e `AbortSignal`: nenhum handler roda depois, nenhum timer fica.
- `headers` como função: chamada a cada conexão.

## Pontos em aberto

Precisam de verificação antes ou durante a implementação:

1. **Ruby 3.4:** as provas de fila e scheduler rodaram só no 4.0.10 (o único
   instalado). A CI cobre o 3.4; até lá, o comportamento do `Thread::Queue`
   no 3.4 não está conferido.
2. **Corte das fibers de stream:** o `RequestTracker` corta fibers de request
   com `Fiber.scheduler.raise`; falta provar o mesmo na fiber do corpo em
   stream (que é outra fiber).
3. **Leitura e escrita no mesmo socket do `PubSub`:** mandar `SUBSCRIBE` de
   uma fiber enquanto a leitora está em `next_event` não foi provado seguro no
   `redis-client`. Alternativa se não for: a fiber leitora manda os comandos
   pendentes entre leituras curtas.
4. **Queda e volta do Redis:** sem Redis na máquina da revisão; o
   comportamento do `next_event` numa queda real (que erro, em quanto tempo)
   vem do código, não de prova.
5. **Proxy do Vite:** repassa SSE sem bufferizar? Não testado.
6. **Duas inscrições na mesma fiber** (revogação ativa pelo projeto): o
   `forward` consome uma inscrição; esperar em duas filas ao mesmo tempo
   pediria uma fila comum ou uma segunda fiber. Fica de fora desta versão, a
   não ser que a revisão peça.
7. **Escala:** quantos streams por processo com latência aceitável; o padrão
   de 1 000 é provisório até o benchmark.

## Decisões para aprovar

1. **`subscribe` antes do snapshot, com `stream(updates)` adotando a
   inscrição** (em vez do `follow` da revisão 1).
2. **`forward` sem bloco;** transformar é com `subscription.each`.
3. **`boto.end` reservado** para o cliente saber quando não reconectar.
4. **Erro de serialização fecha o stream** (não pula o evento).
5. **Redis fora ao abrir: 503 na hora,** e queda com streams abertos fecha
   todos.
6. **`publish` com Redis fora levanta erro** (padrão), com
   `on_publish_error: :log` como opção.
7. **`publish` dentro de `transaction` é erro** (em vez de adiar para o
   commit).
8. **`max_connections` padrão 1 000** até o benchmark, e `max_per_client`
   novo (20).
9. **Revogação:** só na abertura, limitada pelo `max_duration`; revogação
   ativa fica para outra proposta.

## Fora de escopo

- **WebSocket:** fica para quando o cliente precisar mandar mensagens com
  frequência pela mesma conexão (chat, edição colaborativa). Pede upgrade no
  Falcon, proxy de WebSocket no gateway e um modelo de mensagens de entrada.
  O store do `:pubsub` serve de canal para ele depois.
- **Entrega garantida e replay pelo Boto** (fila persistente, Redis Streams).
- **Postgres `LISTEN/NOTIFY`** como store: dá para acrescentar pela mesma
  interface.
- **Limite global de conexões por usuário** e **revogação ativa** de streams.
- **Gerador:** `boto generate endpoint` com eventos.

## Alternativas descartadas

- **`emit` do snapshot antes do `follow` (revisão 1):** um evento publicado
  entre os dois se perdia.
- **`follow` com bloco:** juntava inscrição, consumo, transformação e
  emissão numa chamada só.
- **`EventSource` no cliente gerado:** não manda `Authorization`; o token
  teria de ir na query string.
- **`Async::Queue`:** o core passaria a depender do Async; o `Thread::Queue`
  já cede a vez no scheduler.
- **`SizedQueue` bloqueando o publicador:** um cliente lento seguraria quem
  publica.
- **Manter streams abertos durante a queda do Redis:** perderiam mensagens
  sem o cliente saber.
- **Mandar o erro como evento SSE:** exporia detalhe interno e misturaria
  erro com contrato.
- **WebSocket primeiro:** mais peças para um caso que o SSE cobre na maioria
  das vezes.
- **Store em memória como padrão silencioso, sem plugin:** em produção com
  vários processos, os eventos sumiriam sem erro.
- **Canal escolhido pelo cliente (`/_boto/subscribe?channel=`):** a
  autorização por canal viraria um segundo sistema de permissões.
- **Long polling:** cada evento custa um request novo, com o `:auth` e a
  latência de reabrir a conexão.
