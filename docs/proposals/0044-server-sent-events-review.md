# 0044: Server-Sent Events, revisão arquitetural

Status: aprovada

Predecessora: [0043](0043-server-sent-events.md). Esta proposta revê a
decisão da 0043 depois de uma revisão arquitetural e de provas contra as
dependências reais. A 0043 fica como registro; o que for aprovado aqui
substitui o que ela dizia.

## 1. Contexto e motivação

Um endpoint do Boto sempre responde JSON de uma vez: o `ResponseBuilder`
passa o retorno do `call` por `JSON.generate` e fecha a resposta. Não há como
manter a conexão aberta e mandar eventos (status de um pedido, notificações,
painéis ao vivo). Hoje o único caminho é um `Boto::Middleware` devolvendo um
corpo Rack em stream, e esse caminho perde params tipados, `authorize`,
OpenAPI, o cliente TypeScript e a telemetria.

A 0043 propôs SSE com `events`, `stream`, `follow`, `publish` e o plugin
`:pubsub`. A revisão achou problemas que a 0044 corrige:

- **Perda de eventos:** `emit` do snapshot antes do `follow` deixa uma janela
  em que um evento publicado some.
- **Premissas não verificadas:** fila no fiber scheduler, detecção de
  desconexão, shutdown com stream aberto e reconexão do Redis.
- **Contratos incompletos:** erros depois dos headers, `Last-Event-ID`,
  garantias de entrega, revogação, limites e cliente TypeScript.
- **`follow` com responsabilidades demais:** inscrição, consumo,
  transformação e emissão numa chamada.

## 2. Objetivos

- Endpoint SSE com params, `:auth`, `authorize`, `rate_limit`, OpenAPI,
  cliente TypeScript e telemetria, como qualquer endpoint.
- Canal entre processos (`:pubsub`), em memória no dev e Redis em produção.
- Transição entre snapshot e ao vivo **sem janela de perda**.
- Contratos explícitos de erro, reconexão, ids e garantias de entrega.
- Shutdown que nunca fica preso numa conexão SSE.
- Muitas conexões por processo sem uma thread por conexão, com capacidade
  medida, não prometida.

## 3. Não objetivos

- **WebSocket.** O store do `:pubsub` serve a ele no futuro, mas o core não
  ganha agora uma abstração genérica de tempo real.
- **Entrega exatamente uma vez,** fila persistente ou replay pelo Boto
  (Redis Streams, Kafka). O replay é do projeto.
- **Postgres `LISTEN/NOTIFY`** como store (dá para acrescentar depois pela
  mesma interface).
- **Revogação ativa pelo Boto** e **limite global de conexões por usuário.**
- **Gerador:** `boto generate endpoint` com eventos.
- **Dependência nova obrigatória:** o core continua com `rack`, `zeitwerk` e
  `marcel`.

## 4. Análise da arquitetura atual

Tudo abaixo foi conferido no código do Boto ou das dependências instaladas
(Ruby 4.0.10, async 2.46.0, falcon 0.57.0, protocol-rack 0.23.0,
protocol-http1 0.41.1, async-http 0.105.0, redis-client 0.31.0), com scripts
de prova fora do repositório.

**No Boto:**

| Peça | O que faz hoje | Consequência para o SSE |
| --- | --- | --- |
| `App#run` e `ResponseBuilder` | O retorno do `call` vira JSON; erro vira `Boto::Problem`. | O stream precisa de um tipo de retorno próprio (`Boto::Stream`). |
| `App#call` | Num HEAD, troca o corpo por `[]`. | O stream precisa ser fechado pelo App nesse caso. |
| `Guard` (`authorize`), plugins de endpoint (`:auth`, `rate_limit`) | Rodam antes do `call`. | Valem para a abertura do stream, não depois. |
| `env["boto.principal"]` | O principal autenticado. | Chave do limite por cliente. |
| `Schema.serialize` | Aceita objeto ou Hash; lê a chave em símbolo ou em string. | Mensagem vinda do Redis (JSON, chaves string) passa pelo schema. |
| `Boto::Concurrency` | `concurrently` é proibido dentro de `transaction` (chave `boto.transaction`). | O `publish` usa a mesma detecção. |
| Plugins | `start`, `drain` e `stop` pelo `PluginLifecycle`; o `:database` é plugin sem middleware. | O `:pubsub` segue esse formato; abre conexões no `start` de cada worker. |
| `Server#drain` (CLI) | `app.drain!`, pausa, fecha listeners, espera o `RequestTracker` até o `shutdown_timeout`, corta com `Fiber.scheduler.raise(..., Async::Cancel)`, para as tasks. | Precisa conhecer os streams. |
| `RequestTracker` | Acompanha a fiber do `app.call`. | Não vê o corpo em stream. |
| Agente do `:telemetry` | Mede o tempo do `app.call`. | Para um stream, mede até os headers. |
| Gateway em development | Chama os apps no mesmo processo (`Rack::URLMap`). | O stream passa sem mudança. |
| Nenhuma camada (plugins, middlewares, gateway, telemetria) | Troca ou percorre o corpo da resposta. | O corpo em stream chega intacto ao Falcon. |
| Cliente TypeScript gerado | `createClient({ headers })` com objeto fixo, `traceHeaders()`, `recordCall()`, `BotoApiError`. | O `subscribe` reaproveita tudo; `headers` precisa aceitar função. |

**Nas dependências (provado):**

| Fato | Origem |
| --- | --- |
| O protocol-rack trata como stream um corpo que responde a `call` e não a `each`; um corpo com `each` vira enumerável. | `Protocol::Rack::Body.wrap` |
| O corpo em stream roda numa fiber própria, diferente da do `app.call`, e recebe um `Protocol::HTTP::Body::Stream`. | Prova |
| `Protocol::Rack::Body::Streaming#close` chama o `close` do corpo. | Código |
| Cliente fechado é descoberto só na escrita seguinte: `Protocol::HTTP::RemoteError` ("Remote connection closed during flush!"); o `ensure` roda. Na prova, três escritas depois do fechamento. | Prova |
| Com um stream aberto, o `Server#drain` atual devolve `true` na hora e o `stop_servers` não interrompe o corpo: ele seguiu escrevendo até o processo ser morto. | Prova |
| `Fiber.scheduler.raise(fiber, Async::Cancel)` na fiber do corpo em stream interrompe um `sleep` longo, e o `ensure` roda. | Prova |
| `Thread::Queue#pop` no reactor do Async suspende só a fiber: 20 000 fibers esperando, uma thread no processo, outras fibers rodando. | Prova |
| `pop(timeout:)` devolve `nil` no prazo sem travar o reactor; `close` acorda quem espera (devolve `nil`); push de outra thread acorda a fiber; `SizedQueue#push(x, true)` cheio levanta `ThreadError`. | Prova |
| `RedisClient#pubsub` tira a conexão do cliente; `PubSub#next_event(timeout)` devolve `nil` no prazo e levanta `ConnectionError` sem conexão; o próprio gem diz que o `PubSub` não reconecta sozinho. | Código do redis-client |

## 5. Decisões arquiteturais

| # | Decisão | Por quê |
| --- | --- | --- |
| D1 | `subscribe` antes do snapshot; `stream(inscrição)` adota a inscrição. | Fecha a janela de perda da 0043 com a menor mudança de API: a fila da inscrição guarda o que chega enquanto o snapshot é lido. |
| D2 | `subscribe` aceita vários canais numa inscrição (uma fila). | Uma fiber espera em uma fila só; permite canal de controle (revogação pelo projeto) sem segunda fiber. |
| D3 | `follow` some; ficam `subscribe`, `Subscription#each`/`close`, `emit` e o atalho `forward` sem bloco. | Uma peça por responsabilidade; transformar é um `each` comum em Ruby. |
| D4 | `Thread::Queue` por inscrição, com limite controlado pelo store (não `SizedQueue`). | Provado compatível com o scheduler do Async, sem dependência nova no core; o publicador nunca bloqueia. |
| D5 | Heartbeat é o prazo do `pop`, sem timer nem fiber extra. | Uma fiber por conexão; o heartbeat também descobre cliente que saiu. |
| D6 | Depois dos headers, nenhum erro vira evento; `event: boto.end` só no fim normal. | Não expõe detalhe interno; o cliente decide reconectar por um sinal só. |
| D7 | Erro de serialização fecha o stream. | É bug; pular o evento esconderia o defeito e deixaria o cliente com estado errado. |
| D8 | Ids são do projeto, opacos; o Boto só compara inteiros no `after:`. | O Boto não sabe a ordem dos dados do projeto. |
| D9 | Redis fora ao abrir: 503 antes dos headers. Queda com streams abertos: todos fecham. | Um stream aberto sem inscrição perderia eventos sem ninguém saber. |
| D10 | `publish` com o store fora levanta `Boto::PubSub::Unavailable` (padrão); `on_publish_error: :log` opcional. | Falha visível por padrão; quem prefere contar e seguir escolhe. |
| D11 | `publish` dentro de `transaction` é erro. | Igual ao `concurrently`; evento de transação desfeita não chega ao cliente. Adiar para o commit fica para depois. |
| D12 | O `Stream::Registry` do App fecha os streams no `drain!`; o `Server#drain` espera e corta os que sobrarem dentro do `shutdown_timeout`. | O shutdown atual não termina com stream aberto (provado). |
| D13 | Autorização só na abertura, limitada pelo `max_duration`. | Reautorizar durante a conexão pediria um mecanismo novo; o limite é documentado. |
| D14 | `max_connections` 1 000 por processo até o benchmark; `max_per_client` e `queue_size` configuráveis. | 10 000 nunca foi medido. |
| D15 | Cliente gerado com `fetch` e `ReadableStream`; `headers` aceita função. | `EventSource` não manda `Authorization`; o token renovado entra na reconexão. |
| D16 | Na conexão de assinatura do Redis, uma fiber leitora é dona do socket e manda os `SUBSCRIBE`/`UNSUBSCRIBE` entre leituras. | Evita ler e escrever no mesmo socket de duas fibers, o que não está provado seguro no redis-client. |

## 6. API pública

### Endpoint

```ruby
# apps/pedidos/endpoints/orders/updates.rb
class Pedidos::Orders::Updates < Boto::Endpoint
  get "/orders/:id/updates"
  param :id, Integer
  events status: OrderStatusSchema, item: OrderItemSchema
  authorize { |user, id:| Orders.owner?(id, user) }

  def call(id:)
    updates = subscribe "orders:#{id}"     # 1. inscreve primeiro (store fora: 503 em JSON)
    order = Orders.find(id) or not_found   # 2. snapshot depois (404 em JSON; a inscrição fecha)

    stream(updates) do |events|
      events.emit :status, order, id: order.version
      events.forward updates, after: order.version   # 3. ao vivo, sem repetir o snapshot
    end
  end
end
```

- **`events nome: Schema, ...`** declara o endpoint como SSE e o contrato de
  cada evento. Não combina com `returns` nem com `body` (erro no boot). Nomes
  seguem `/\A[a-z][a-z0-9_]*\z/`; nomes que começam com `boto` são
  reservados.
- **`subscribe(*canais)`** (endpoint, antes ou dentro do `stream`) abre uma
  `Boto::PubSub::Subscription` com uma fila para todos os canais. Só volta
  com a inscrição ativa (no Redis, depois da confirmação do `SUBSCRIBE`). A
  partir daí, tudo o que for publicado fica na fila até ser consumido.
- **`stream(*inscrições) { |events| ... }`** devolve a resposta em stream. As
  inscrições passadas pertencem ao stream e fecham com ele. Uma inscrição
  aberta no `call` e não passada ao `stream` é fechada pelo App quando o
  `call` termina, inclusive com exceção.
- **Antes do `stream`** é um request normal: `not_found`, `unauthorized`,
  erro de params, limite e falha do `subscribe` respondem em JSON com o status
  certo. Um endpoint com `events` que não devolve `stream` é erro (500 com
  `OutputError`).
- **O bloco roda uma vez por conexão.** Quando termina, a conexão fecha (veja
  a seção 13).

### `events` (dentro do bloco)

| Método | O que faz |
| --- | --- |
| `emit(nome, dado, id: nil)` | Serializa pelo schema do evento e escreve. Nome não declarado: `ArgumentError`. |
| `forward(inscrição, after: nil)` | Consome a inscrição e emite cada mensagem até a conexão acabar, com heartbeat enquanto espera. Com `after:` inteiro, pula mensagens com `id` inteiro menor ou igual. |
| `last_id` | O `Last-Event-ID` validado, ou `nil` (seção 12). |
| `closed?` | A conexão acabou (cliente, drain, `max_duration`, fila cheia, queda do store). |

### `Subscription`

| Método | O que faz |
| --- | --- |
| `each { \|mensagem\| }` | Bloqueia a fiber e entrega cada `Boto::PubSub::Message` (`channel`, `event`, `data`, `id`) até a inscrição fechar. Dentro de um stream, escreve o heartbeat enquanto espera. |
| `close` | Idempotente. Tira a fila dos canais e acorda quem espera. |
| `closed?`, `close_reason` | Fechada, e por quê (`:closed`, `:overflow`, `:unavailable`, `:draining`). |

Transformar ou filtrar é um `each` comum:

```ruby
stream(updates) do |events|
  updates.each do |message|
    next unless message.event == :item
    events.emit :item, enrich(message.data), id: message.id
  end
end
```

Canal de controle (revogação pelo projeto, D2):

```ruby
updates = subscribe "orders:#{id}", "users:#{principal.id}:control"

stream(updates) do |events|
  updates.each do |message|
    # fecha sem boto.end: o cliente reconecta, e o authorize decide de novo
    next events.close(reconnect: true) if message.event == :revoked
    events.emit message.event, message.data, id: message.id
  end
end
```

O fim do bloco é sempre fim normal (`boto.end`, o cliente não reconecta).
Para fechar pedindo reconexão, o bloco chama `events.close(reconnect: true)`,
que fecha a conexão e as inscrições do stream, então o `each` termina.

Sem canal, o loop é do projeto, e o `sleep` cede a vez no scheduler; nesse
caso não há heartbeat, e o próprio `emit` descobre a desconexão:

```ruby
stream do |events|
  until events.closed?
    events.emit :status, Orders.find(id)
    sleep 5
  end
end
```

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

- `publish(canal, evento, dado, id: nil)` em endpoint, operation e
  middleware, como o `concurrently`.
- O dado vira JSON no `publish`, também no store em memória (o dev se
  comporta como o Redis): Hash, Array, primitivos ou `Boto::Model`. Quem
  recebe serializa pelo schema do evento; campo não declarado não sai.
- Dentro de `transaction`: erro (D11).
- Store fora: `Boto::PubSub::Unavailable` (D10).

### Plugin `:pubsub`

```ruby
# apps/pedidos/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :pubsub                                   # em memória
end

# apps/pedidos/config/environments/production/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :pubsub, store: Boto::Redis::PubSubStore.new(url: -> { ENV["REDIS_URL"] }),
                      on_publish_error: :raise         # ou :log
end
```

Sem o `:pubsub`, `subscribe` e `publish` levantam
`Boto::PubSub::NotConfigured` dizendo onde ligar; o `emit` funciona sem ele.

### Limites: `config/app.rb`

```ruby
Boto.configure do |app|
  app.streams heartbeat: 15, max_duration: 3600, max_connections: 1_000,
              max_per_client: 20, queue_size: 100
end
```

| Opção | Padrão | O que faz |
| --- | --- | --- |
| `heartbeat:` | 15 s | Comentário `:` enquanto o stream espera numa inscrição. |
| `max_duration:` | 3600 s | Fecha sem `boto.end`; o cliente reconecta e passa pelo `:auth` e pelo `authorize` de novo. |
| `max_connections:` | 1 000 **por processo** | Acima: 503 em JSON com `Retry-After`. Total real = processos × réplicas × valor. Provisório até o benchmark. |
| `max_per_client:` | 20 **por processo** | Streams abertos ao mesmo tempo por principal (ou IP do `Boto::ClientIp`, sem auth). Acima: 429. |
| `queue_size:` | 100 mensagens | Por inscrição. Cheia, a inscrição fecha com `:overflow` e o stream fecha. |

O `retry:` mandado na abertura é fixo (3 s), base da espera do cliente.

### OpenAPI

Resposta 200 com `content-type: text/event-stream`, `oneOf` com os schemas dos
eventos e a extensão `x-boto-events` (nome -> schema), lida pelo gerador do
cliente. 429 e 503 declarados.

## 7. Arquitetura interna

**`boto-rb` (core):**

| Arquivo | Conteúdo |
| --- | --- |
| `endpoint/endpoint/dsl/events.rb` | `Endpoint::Dsl::Events`: `events`, validado no boot. |
| `http/stream.rb` | `Boto::Stream`: corpo Rack 3 com `call(stream)` e `close` idempotente, **sem `each`**. |
| `http/stream/writer.rb` | `Stream::Writer`: `emit`, `forward`, `close(reconnect:)`, `last_id`, `closed?`, formato SSE, heartbeat. |
| `http/stream/registry.rb` | `Stream::Registry`: streams abertos do App, limites, drain e a fiber de cada stream. |
| `http/stream/last_event_id.rb` | Lê e valida o `Last-Event-ID`. |
| `pub_sub.rb` | `Boto::PubSub`: interface do store, `publish`, `NotConfigured`, `Unavailable`. |
| `pub_sub/subscription.rb` | `Subscription`: fila, canais, `each`, `close`, motivo. |
| `pub_sub/message.rb` | `Message = Data.define(:channel, :event, :data, :id)`. |
| `pub_sub/memory_store.rb` | Store em memória, um por processo, dividido pelos projetos da solution. |
| `plugins/pub_sub.rb` | Plugin `:pubsub` (só ciclo de vida). |
| `configuration/streams.rb` | `app.streams`. |
| `http/app.rb`, `http/app/response_builder.rb` | `Boto::Stream` vira a tripla SSE; inscrições não adotadas fecham no fim do `call`; HEAD fecha o stream. |
| `openapi/operation.rb` | `text/event-stream`, `x-boto-events`, 429, 503. |

**Interface do store** (não sabe de SSE, então um transporte futuro a usa):
`subscribe(canais, queue_size:) -> Subscription`, `publish(canal, payload)`,
`start`, `drain`, `stop`, `available?`.

**`boto-rb-redis`:** `redis/pub_sub_store.rb` (`Boto::Redis::PubSubStore`).

**`boto-rb-cli`:** `server.rb` (o `drain` espera e corta streams),
`frontend/type_script_operation.rb` (`subscribe`),
`frontend/type_script_client.rb` (`headers` como função),
`frontend/type_script_events.rb` (gera `src/api/boto/events.ts`), e em
`warnings/` dois avisos do `boto check`: endpoint com `events` sem `:pubsub`, e
`:pubsub` em memória em produção com mais de um processo.

**`boto-rb-telemetry`:** as métricas da seção 14. **`boto-rb-gateway`:** nada
em produção; em development o stream passa direto, e o painel mostra as
métricas novas na rota.

## 8. Ciclo de vida das conexões

1. **Roteamento e plugins:** como qualquer request (`:cors`, `:hosts`,
   `:auth`, `rate_limit`, `authorize`).
2. **`call` até o `stream`:** `subscribe`, snapshot, validações. Qualquer
   erro responde em JSON; inscrições abertas fecham.
3. **Reserva:** o `ResponseBuilder` pede uma vaga ao `Registry`
   (`max_connections`, `max_per_client`, drenando). Sem vaga: 503 ou 429 em
   JSON, e as inscrições fecham.
4. **Headers:** `200`, `content-type: text/event-stream`,
   `cache-control: no-cache`, `x-accel-buffering: no`, sem `content-length`.
   O corpo é o `Boto::Stream`.
5. **Corpo:** o Falcon chama `call(stream)` numa fiber nova. O `Stream`
   registra a fiber no `Registry`, escreve `retry: 3000` e roda o bloco.
6. **Fim:** o bloco termina (escreve `boto.end`), ou levanta, ou a conexão é
   fechada (cliente, `max_duration`, drain, fila cheia, store). O `ensure` do
   corpo chama `Stream#close`: fecha inscrições, solta a vaga, conta a
   métrica.
7. **Corpo nunca iniciado** (HEAD, conexão caída antes): o App ou o
   `Streaming#close` do protocol-rack chama o mesmo `Stream#close`.

O `max_duration` é conferido no `pop` (prazo = o menor entre heartbeat e o
tempo que falta) e no `emit`.

## 9. Concorrência e Fiber Scheduler

- **Uma fiber por conexão,** a do corpo, criada pelo Falcon. Ela espera no
  `pop` da fila da inscrição; não há thread por conexão.
- **Fila:** `Thread::Queue`. Provado no Ruby 4.0 com o Async 2.46: suspende
  só a fiber; `pop(timeout:)` volta `nil` no prazo (heartbeat), `closed?`
  separa prazo de fechamento, e `close` acorda quem espera. O core não passa a
  depender do Async.
- **Limite da fila:** o store confere `size >= queue_size` antes do push; se
  cheia, fecha a inscrição com `:overflow`. O publicador nunca espera.
- **Publicar no store em memória:** percorre as inscrições do canal e faz um
  push em cada fila, na fiber de quem publica. Um `Mutex` (que também cede a
  vez no scheduler) protege o mapa de canais.
- **Escrita:** só a fiber do corpo escreve no stream; não há escrita
  concorrente.
- **Ruby 3.4:** as provas rodaram só no 4.0.10, o único instalado na revisão.
  O `Thread::Queue` integra com o scheduler desde o Ruby 3.0 (ganchos `block`
  e `unblock`), mas a prova no 3.4 fica para a CI (seção 19).
- **Custo de acordar:** numa prova exploratória (não é benchmark: máquina de
  desenvolvimento, sem escrita no socket), acordar 20 000 fibers paradas levou
  cerca de 1,6 s. A latência de entrega num canal com milhares de assinantes
  num processo cresce com isso; o benchmark mede.

## 10. PubSub e Redis

**Store em memória (core):** um por processo, criado no boot da solution e
dividido pelos projetos: em development, um `publish` no `pedidos` chega a um
stream no `notificacoes`. Não atravessa processos: com `--processes` maior
que 1, o `boto check` avisa.

**`Boto::Redis::PubSubStore` (`boto-rb-redis`):**

- **Conexão de assinatura:** uma por processo, aberta no `start` do plugin
  (depois do fork), pelo `RedisClient#pubsub`. Publicar usa um pool separado,
  como o do `RateLimitStore`.
- **Fiber leitora dona do socket (D16):** faz `next_event(timeout)` com prazo
  curto e, entre leituras, manda os `SUBSCRIBE`/`UNSUBSCRIBE` pendentes. O
  `subscribe` do endpoint espera a confirmação do Redis, com o próprio prazo;
  se o canal já está assinado no processo, volta na hora. O prazo curto
  limita a latência de uma nova inscrição; o valor sai do benchmark.
- **Distribuição local:** a leitora entrega cada mensagem às filas das
  inscrições do canal, no processo.
- **Limpeza:** `UNSUBSCRIBE` quando o último assinante local de um canal
  sai.
- **Prefixo e isolamento:** `boto:pubsub:<solution>:` antes do canal. Duas
  solutions no mesmo Redis não se veem. O nome do canal nunca vai a log nem a
  métrica.
- **Indisponível ao abrir:** `subscribe` falha logo (`Unavailable`), e o
  endpoint responde 503 em JSON com `Retry-After`, antes dos headers. Não
  segura a conexão esperando a volta.
- **Queda com streams abertos:** fecha **todas** as inscrições do processo
  com `:unavailable`; os streams fecham sem `boto.end`, e os clientes
  reconectam e pegam o snapshot de novo. Depois reconecta com espera crescente
  e assina de novo os canais que voltarem a ter assinante.
- **Durante a queda:** mensagens publicadas são perdidas; `publish` segue a
  D10. **O Redis Pub/Sub não tem persistência nem replay.**
- **Shutdown:** `drain` para de aceitar inscrições; `stop` dá `UNSUBSCRIBE`
  em tudo, para a leitora e fecha a conexão e o pool.

## 11. Segurança

**Garantia:** `:auth` e `authorize` rodam **na abertura**. A conexão segue com
a permissão que tinha ao abrir por no máximo `max_duration`. Uma permissão
revogada continua valendo para streams abertos até eles fecharem e
reconectarem.

- **Expiração do token:** o stream não confere o token de novo; quem precisa,
  usa um `max_duration` menor que a vida do token.
- **Renovação:** o cliente gerado chama `headers()` a cada conexão, então a
  reconexão usa o token renovado.
- **Revogação ativa pelo projeto:** canal de controle na mesma inscrição
  (D2) e `events.close(reconnect: true)`; a reconexão passa pelo `authorize`.
- **Revogação ativa pelo Boto:** fora desta proposta. O `Registry` já sabe o
  principal de cada stream; fechar por principal entre processos fica para
  outra proposta.
- **Rate limiting:** o `rate_limit` do endpoint conta aberturas (reconexões
  em loop inclusive); com o store Redis do `:rate_limit`, entre processos.
- **Por usuário:** `max_per_client` conta conexões abertas ao mesmo tempo,
  **por processo**. Um limite global fica de fora.
- **Abuso:** `max_connections`, `max_per_client`, `rate_limit` na abertura,
  fila limitada e `max_duration`.
- **Token no header,** nunca na query string.
- **O endpoint escolhe o canal,** com params validados e depois do
  `authorize`; não existe endpoint genérico de assinatura.
- **Contrato:** todo evento passa pelo schema, inclusive os do canal.
- **Formato SSE:** nome validado no boot, `id` sem CR, LF ou NUL e com até
  256 bytes, dado em JSON (o `JSON.generate` não escreve quebra de linha
  crua).

## 12. Recuperação e replay

| Assunto | Contrato |
| --- | --- |
| Formato do id | String opaca no fio. `Integer` ou `String` no Ruby. |
| Quem gera | O projeto, no `emit` ou no `publish`. O Boto nunca gera. |
| Ordem | O Boto só compara ids no `after:`, e só inteiros. `last_id` só de dígitos (sem zero à esquerda, até 18 dígitos) chega como `Integer`; o resto como `String`. |
| Id inválido no `emit`/`publish` | `ArgumentError` (bug do projeto). |
| `Last-Event-ID` inválido no request | `last_id == nil`, como se não viesse. |
| Duplicata | Possível entre snapshot e fila, e entre replay e fila. Com ids inteiros e `after:`, descartada. Sem isso, o cliente precisa ser idempotente. |
| Histórico indisponível ou cursor desconhecido | O projeto manda o snapshot inteiro. |
| Entrega | No máximo uma vez por inscrição; sem lacuna na transição quando se inscreve antes; **exatamente uma vez não existe.** |

Replay sem lacuna (o histórico é do projeto):

```ruby
def call(id:)
  updates = subscribe "orders:#{id}"        # antes de ler qualquer coisa
  order = Orders.find(id) or not_found

  stream(updates) do |events|
    cursor = events.last_id
    missed = cursor.is_a?(Integer) && OrderEvents.since(id, cursor)   # nil: histórico já apagado
    if missed
      missed.each { |e| events.emit e.name, e.data, id: e.seq }
      cursor = missed.last&.seq || cursor
    else
      events.emit :status, order, id: order.version
      cursor = order.version
    end
    events.forward updates, after: cursor
  end
end
```

Isso só fica sem lacuna se o `seq` do histórico e o `id` do `publish` forem
a mesma sequência e crescerem na ordem do commit; quem garante é o projeto.

## 13. Tratamento de erros

**Antes dos headers** (até o `stream` devolver e a vaga ser reservada):
status HTTP e `application/problem+json`, como qualquer endpoint.

**Depois dos headers:**

| Situação | Encerra | Log | Métrica | `boto.end` |
| --- | --- | --- | --- | --- |
| Bloco termina | Sim | — | `closed{end}` | Sim |
| `events.close(reconnect: true)` | Sim | — | `closed{end}` | Não |
| Cliente sai (`Protocol::HTTP::RemoteError`, `EPIPE`, `IOError` na escrita) | Sim | — | `closed{client}`, `write_failures` | — |
| Exceção no bloco (`StandardError`) | Sim | Uma linha com classe, mensagem, backtrace e rota, pelo log do App | `closed{error}` | Não |
| Erro de serialização | Sim | Como exceção | `closed{error}`, `serialization_failures` | Não |
| `max_duration` | Sim | — | `closed{max_duration}` | Não |
| Drain | Sim | — | `closed{shutdown}` | Não |
| Fila cheia | Sim | Aviso sem dado | `closed{overflow}` | Não |
| Queda do store | Sim, todas do processo | Uma linha por queda, sem URL | `closed{pubsub}`, `pubsub_disconnects` | Não |
| `Async::Cancel` e outras `Exception` | Propaga; o `ensure` limpa | — | `closed{shutdown}` | Não |

- Nenhuma exceção vira evento SSE, e o motivo do fechamento não vai ao
  cliente.
- **O cliente decide só por `boto.end`:** recebeu, não reconecta; não
  recebeu, reconecta.

**No cliente, na abertura:** 4xx (fora 408 e 429) não reconecta e rejeita
`done` com `BotoApiError`; 408, 429, 5xx e erro de rede reconectam,
respeitando `Retry-After`.

## 14. Telemetria

A latência da rota de um stream é o tempo até os headers (o agente já mede o
`app.call`, que termina ali). A duração da conexão nunca entra nos
percentis da rota.

| Métrica | Tipo | Dimensão |
| --- | --- | --- |
| `streams_open` | gauge | processo |
| `streams_opened` | contador | rota |
| `streams_resumed` (abriu com `Last-Event-ID`: reconexão vista pelo servidor) | contador | rota |
| `streams_rejected` | contador | rota × (`max_connections`, `max_per_client`, `draining`, `pubsub`) |
| `streams_closed` | contador | rota × (`end`, `client`, `max_duration`, `shutdown`, `overflow`, `error`, `pubsub`) |
| `stream_duration` | histograma | rota |
| `stream_events_sent` | contador | rota |
| `stream_serialization_failures` | contador | rota |
| `stream_write_failures` | contador | rota |
| `stream_queue_overflows` | contador | rota |
| `pubsub_published`, `pubsub_publish_failures` | contador | processo |
| `pubsub_subscriptions` | gauge | processo |
| `pubsub_disconnects`, `pubsub_reconnects` | contador | processo |

Cardinalidade: rotas × motivos fixos, ou processo. Canal, principal, id de
evento e IP nunca são dimensão.

## 15. Shutdown

O caminho atual é `ServiceLoop` -> `Server#drain(delay:, timeout:)`. Com a
0044:

1. **Bloqueio:** `app.drain!` (o primeiro passo do `Server#drain`) marca o
   `Registry` como drenando; stream novo recebe 503 em JSON com
   `Retry-After`, antes dos headers. O `drain` do `:pubsub` recusa inscrições
   novas.
2. **Encerramento:** o mesmo `drain!` fecha cada stream: o writer fica
   fechado (o próximo `emit` termina o bloco) e as filas das inscrições
   fecham.
3. **Fibers suspensas:** quem espera no `pop` acorda pelo `close` da fila. Um
   bloco parado em outra coisa (um `sleep` longo, uma consulta lenta) só
   percebe ao voltar; para esses, o `Server#drain` espera o `Registry`
   esvaziar e, no fim do prazo, corta a fiber registrada com
   `Fiber.scheduler.raise(fiber, Async::Cancel)`, o mesmo mecanismo do
   `RequestTracker` (provado na fiber do corpo).
4. **Inscrições:** fecham no `ensure` do corpo; o store em memória tira as
   filas; o Redis dá `UNSUBSCRIBE` nos canais vazios, e o `stop` do plugin
   fecha o resto.
5. **Recursos:** `Stream#close` é idempotente e solta vaga, fiber e
   inscrições, seja pelo `ensure`, pelo `Streaming#close` do protocol-rack ou
   pelo App num HEAD.
6. **Prazo:** requests e streams dividem o mesmo `shutdown_timeout`; o drain
   dos streams não soma tempo a ele.
7. **Cliente:** vê o fim sem `boto.end` e reconecta com jitter, noutro
   processo ou réplica.

## 16. Cliente TypeScript

```ts
import { createClient } from "./api/pedidos";

const pedidos = createClient({ headers: async () => ({ Authorization: `Bearer ${await auth.token()}` }) });

const sub = pedidos.ordersUpdates.subscribe(
  { id: 42 },
  {
    status: (order, { id }) => setStatus(order.status),   // order: OrderStatus, tipado
    item: (item) => addItem(item),
  },
  { onOpen: () => setLive(true), onReconnect: () => setLive(false) },
);

sub.done.catch((error) => showError(error));   // 4xx: parou de vez
sub.stop();                                    // ao desmontar
```

**Contrato público:**

```ts
type Headers = Record<string, string>;
type HeadersSource = Headers | (() => Headers | Promise<Headers>);

interface SubscribeOptions {
  signal?: AbortSignal;          // abortar equivale a stop()
  lastEventId?: string;          // retomar de um cursor guardado
  onOpen?: () => void;
  onReconnect?: (attempt: number, delayMs: number) => void;
}

interface Subscription {
  stop(): void;                  // idempotente; nenhum handler roda depois
  readonly lastEventId: string | undefined;
  readonly done: Promise<void>;  // resolve com stop() ou boto.end; rejeita com BotoApiError num 4xx fatal
}
```

- **Autenticação:** `createClient({ headers })` aceita objeto (como hoje) ou
  função síncrona ou assíncrona, chamada a cada conexão.
- **Transporte:** `fetch` com `ReadableStream`, `Accept: text/event-stream`,
  `Last-Event-ID`, `traceparent` do `traceHeaders()` e `recordCall()` com o
  status e o tempo até os headers.
- **Parser incremental** (em `src/api/boto/events.ts`, pelas regras do SSE da
  especificação HTML):
  - `TextDecoder` com `stream: true` (caractere UTF-8 partido entre chunks);
  - buffer de texto; o evento só sai na linha em branco: evento partido em
    vários chunks e vários eventos num chunk funcionam;
  - fim de linha `\n`, `\r\n` ou `\r` (um `\r` no fim do chunk espera o
    próximo para saber se vem `\n`); BOM no início ignorado;
  - linhas `:` ignoradas (heartbeat e comentários); campo sem `:` vale com
    valor vazio; um espaço depois do `:` é removido;
  - `data:` em várias linhas junta com `\n`; `id` com NUL ignorado; `retry`
    só com dígitos;
  - o `lastEventId` muda quando o campo `id` aparece e vale a partir do
    despacho;
  - evento desconhecido é ignorado.
- **Reconexão:** espera = base (`retry:`, 3 s) × 2^tentativa, limitada a
  30 s, com jitter total (aleatório entre 0 e o valor); volta à base depois de
  uma conexão que recebeu dados; `Retry-After` vence o cálculo.
- **Erros HTTP:** seção 13.
- **`stop()`:** aborta o `fetch` pelo `AbortController`, cancela o leitor,
  limpa o timer de reconexão, resolve `done` e descarta o que chegar depois.
- **`boto.end`:** resolve `done`, sem reconectar.

## 17. Estratégia de testes

Os testes conferem comportamento (o que chega ao cliente, o que fica aberto),
não chamadas de método.

| Área | Cenários |
| --- | --- |
| Corrida inscrição/snapshot | Store de teste publica entre o `subscribe` e a leitura do snapshot: o evento chega; com `after:`, a duplicata não. Publicações antes do primeiro `emit` saem na ordem. |
| Inscrição pendurada | `not_found` depois do `subscribe`: store sem assinante. HEAD: idem. |
| Fiber scheduler | No Async: fiber parada no `forward` não impede outras; heartbeat no prazo; `close` acorda. Na matriz da CI (3.4, 4.0, YJIT ligado e desligado). |
| Alta concorrência | 5 000 streams num processo recebem um evento e terminam no drain, sem fiber sobrando (contagem de fibers vivas). |
| Erros depois dos headers | Exceção, erro de serialização, cliente que sai (fecha no heartbeat, sem log), `max_duration`, `boto.end` no fim normal, `close(reconnect: true)` sem `boto.end`. |
| Redis (real, pulados sem ele) | Indisponível ao abrir: 503 sem headers SSE. Queda com streams abertos: todos fecham; depois da volta, inscrição nova funciona. Dois processos. Prefixo isola solutions. `stop` sem conexão aberta. |
| Filas e consumidor lento | Cliente que não lê: aquele stream fecha com `overflow`, os outros seguem no prazo. |
| Last-Event-ID e replay | Id inteiro chega como `Integer`; replay sem lacuna e sem duplicata com `after:`; id inválido vira `nil`; `id` inválido no `emit`/`publish` levanta. |
| Segurança | `authorize` passa a negar: o stream aberto segue até o `max_duration`, a reconexão recebe 403. Token vencido: reconexão com 401. Canal de controle fecha o stream. Nome `boto...` recusado no boot. |
| Limites | `max_connections` (503) e `max_per_client` (429) em JSON. |
| Shutdown | Streams no `forward` fecham e o `Server#drain` volta antes do prazo; stream num `sleep` longo é cortado no prazo; stream novo durante o drain: 503; o processo termina. |
| HTTP | Erro antes do `stream` em JSON; headers SSE; pelo gateway em development; pelo proxy do Vite; suíte atual sem regressão. |
| Cliente TS | Golden e `tsc --strict`. Parser com o evento partido em todos os pontos, vários eventos por chunk, UTF-8 partido, `\r\n` partido entre chunks, BOM, comentários, `data` multilinha, `id` com NUL, `retry` inválido. Reconexão: 5xx e rede reconectam, 4xx para, 429/503 com `Retry-After`, backoff e jitter nos limites (relógio e `Math.random` falsos), `boto.end` não reconecta. `stop()` e `AbortSignal`: nenhum handler depois, nenhum timer. `headers` função chamada a cada conexão. |

## 18. Estratégia de benchmarks

`hello` e `db` continuam e não podem regredir (5% em req/s ou p99, ou
qualquer alocação a mais por request). Cenário novo `sse`, sem número
prometido:

| Medida | Como |
| --- | --- |
| Memória por conexão | RSS com 0, 1 000, 5 000 e 10 000 streams parados, dividido pelo número. |
| Conexões simultâneas | Até o `max_connections` e o 503 depois; onde o p99 do heartbeat passa de 1 s. |
| Eventos por segundo | Um publicador e N assinantes num canal; N canais com um assinante cada. |
| Latência de entrega | p50 e p99 entre `publish` e leitura no cliente, com 1, 100 e 1 000 assinantes por canal. |
| CPU | Por processo, com 1 000 e 10 000 streams parados e com eventos. |
| Vários processos | O mesmo com `--processes 4` e o store Redis. |
| Consumidor lento | Um cliente que não lê não atrasa os outros. |
| Nova inscrição no Redis | Tempo do `subscribe` com o canal novo (prazo curto da leitora). |
| Recuperação | Derrubar e subir o Redis: tempo até aceitar inscrições, e nenhum stream aberto sem inscrição. |

## 19. Limitações conhecidas

- **Ruby 3.4 não provado localmente:** só o 4.0.10 estava instalado.
- **Redis real não provado:** sem Redis na máquina da revisão; o
  comportamento numa queda vem do código do redis-client.
- **Leitura e escrita concorrentes no socket do `PubSub`:** não provadas
  seguras; por isso a D16 (a leitora é dona do socket). Se a prova mostrar
  que é seguro, a leitora pode esperar sem prazo curto.
- **Processo depois do corte:** na prova, o `Async::Cancel` chegou à fiber e
  o `ensure` rodou, mas o processo da prova não terminou depois; a causa não
  foi isolada (pode ser o cliente HTTP da própria prova). A implementação
  precisa provar que o processo termina.
- **Proxy do Vite** com SSE: não testado.
- **Autorização só na abertura:** permissão revogada vale até o
  `max_duration` (ou até o canal de controle do projeto).
- **Limites por processo:** `max_connections` e `max_per_client` não são
  globais.
- **Capacidade:** o padrão de 1 000 é provisório; acordar milhares de fibers
  num canal custa tempo (seção 9).
- **Entrega:** no máximo uma vez; o Redis Pub/Sub não persiste; replay é do
  projeto.

## 20. Plano de implementação

O plano detalhado (`docs/plans/`) é escrito depois da aprovação, pela skill
`implement-feature`. A ordem prevista:

1. Provas que faltam (seção 19): Ruby 3.4 na CI, Redis real, fim do processo
   depois do corte, Vite.
2. `Boto::PubSub`, `Subscription`, `Message` e `MemoryStore`, com testes no
   Async.
3. Plugin `:pubsub`, `publish` (com a detecção de `transaction`) e
   `NotConfigured`/`Unavailable`.
4. DSL `events` e `Last-Event-ID`.
5. `Boto::Stream`, `Writer` e `Registry`; integração com `App` e
   `ResponseBuilder` (headers, HEAD, inscrições não adotadas, limites).
6. `Server#drain` com streams.
7. OpenAPI.
8. `Boto::Redis::PubSubStore`.
9. Telemetria e painel.
10. Cliente TypeScript (`events.ts`, `subscribe`, `headers` como função).
11. Avisos do `boto check`.
12. Benchmark `sse` e ajuste dos padrões de `max_connections` e do prazo da
    leitora.
13. README, CHANGELOG (Added; minor) e CLAUDE.md.

## 21. Critérios de aceitação

- Nenhum evento perdido entre `subscribe` e snapshot no teste de corrida.
- Shutdown com streams abertos termina dentro do `shutdown_timeout`, sem
  fiber, inscrição ou conexão Redis sobrando.
- 5 000 streams num processo, com uma thread, no Ruby 3.4 e 4.0 da CI.
- Erros depois dos headers sem detalhe interno no corpo e com a métrica do
  motivo.
- Queda do Redis: nenhum stream aberto sem inscrição.
- Parser do cliente correto com qualquer divisão de chunks.
- `hello` e `db` sem regressão e sem alocação a mais por request.
- Benchmark `sse` rodado, com memória por conexão e o padrão de
  `max_connections` documentados no README.
- As limitações da seção 19 resolvidas ou registradas no README.

## Compatibilidade

Só acréscimos: `events`, `subscribe`, `stream`, `publish`, `:pubsub`,
`app.streams`, `Boto::Redis::PubSubStore`, `subscribe` no cliente e `headers`
como função. O `Server#drain` passa a esperar também os streams; sem streams,
nada muda. Minor; CHANGELOG em "Added".

## Fase do roadmap

Fase 3, antes do template `web`: o Turbo Streams pode usar o mesmo `stream` e
o mesmo `:pubsub` depois.

## Alternativas descartadas

- **`emit` do snapshot antes do `follow` (0043, revisão 1):** janela de
  perda.
- **`follow` com bloco:** juntava inscrição, consumo, transformação e
  emissão.
- **Uma fiber por inscrição para esperar em vários canais:** dobra fibers; a
  inscrição com vários canais resolve com uma fila.
- **Heartbeat numa fiber separada:** outra fiber por conexão e escrita
  concorrente no stream.
- **`Async::Queue`:** o core passaria a depender do Async.
- **`SizedQueue` bloqueando o publicador:** um cliente lento seguraria quem
  publica.
- **Manter streams abertos durante a queda do Redis:** perderiam mensagens
  sem o cliente saber.
- **Mandar o erro como evento SSE:** exporia detalhe interno.
- **`EventSource` no cliente:** não manda `Authorization`.
- **Adiar o `publish` para o commit:** mais um mecanismo de transação; fica
  para depois, com o erro como padrão.
- **Store em memória como padrão silencioso, sem plugin:** eventos sumiriam
  em produção.
- **Canal escolhido pelo cliente:** um segundo sistema de permissões.
- **WebSocket primeiro** e **long polling.**
