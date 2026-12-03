# Plano: Server-Sent Events

Status: concluído (2026-12-03)

Propostas aprovadas: [0043](../proposals/0043-server-sent-events.md) e
[0044](../proposals/0044-server-sent-events-review.md). Onde as duas divergem,
vale a 0044. As referências "§N" abaixo são seções da 0044.

## Objetivo

Endpoints SSE no Boto: `events`, `subscribe`, `stream` e `publish`, o plugin
`:pubsub` (memória no core e Redis na `boto-rb-redis`), shutdown que fecha os
streams, OpenAPI, telemetria, cliente TypeScript com `subscribe` e o
benchmark `sse`.

## Fora de escopo

O que a 0044 deixa de fora (§3):

- WebSocket;
- entrega exatamente uma vez e replay pelo Boto;
- `LISTEN/NOTIFY`;
- revogação ativa pelo Boto;
- limite global por usuário;
- `boto generate` com eventos.

Também fora:

- `publish` adiado para o commit (D11);
- `on_publish_error` diferente de `:raise` e `:log`.

## Peças compartilhadas

Nomes que várias tasks usam; ninguém inventa outro:

```ruby
Boto::PubSub::Message = Data.define(:channel, :event, :data, :id)   # event: Symbol; data: JSON já lido (Hash/Array/primitivo)
Boto::PubSub::Subscription                    # #each(idle: nil, &), #pop(timeout:), #close(reason = :closed), #closed?, #close_reason, #channels
Boto::PubSub::MemoryStore                     # #subscribe(channels, queue_size:), #publish(channel, payload), #start, #drain, #stop, #available?
Boto::PubSub::NotConfigured, ::Unavailable    # < Boto::Error (503 quando chegam ao App antes dos headers)
Boto::PubSub.encode(event, data, id) -> String  # o JSON que trafega no store
Boto::Stream                                  # corpo Rack 3: #call(stream), #close; sem #each
Boto::Stream::Writer                          # o `events` do bloco
Boto::Stream::Registry                        # um por App
Boto::Stream::LastEventId.parse(raw) -> Integer | String | nil
```

Motivos de fechamento (símbolos fixos, usados em log e métrica):
`:end`, `:client`, `:max_duration`, `:shutdown`, `:overflow`, `:error`,
`:pubsub`. Motivos de recusa: `:max_connections`, `:max_per_client`,
`:draining`, `:pubsub`.

**Observador de stream** (task 13), para o core avisar a telemetria sem
depender dela:

```ruby
app.stream_observer = obj   # opened(route, resumed:), rejected(route, reason), closed(route, reason, duration),
                            # event_sent(route), serialization_failed(route), write_failed(route), overflow(route)
```

Sem observador, o core usa um objeto nulo (nenhuma alocação extra).

## Regras para todas as tasks

- Código em inglês, `# frozen_string_literal: true`, Zeitwerk (sem
  `require` de código da própria gem), Minitest.
- Arquivo de código até ~250 linhas e teste até ~400.
- Nada de `Thread.new` no caminho do request.
- O core não depende do Async. Testes que precisam do scheduler usam o
  `async`, que já está no Gemfile de desenvolvimento do core; confirmar na
  task 2.
- Comando de teste sempre com `timeout 300`, nunca em segundo plano.
- Sem `git reset`/`git stash`, e o subagente não faz commit.

## Provas da task 1 (2026-12-03)

Scripts no scratchpad da sessão, fora do repositório.

1. **Ruby 3.4** (`ruby:3.4`, 3.4.13, com e sem YJIT, async 2.46.0):
   `Thread::Queue#pop` com 2 000 fibers esperando e 1 thread, `pop(timeout:)`
   devolve `nil` no prazo com outras fibers rodando, `close` acorda e
   devolve `nil`, push de outra thread acorda a fiber. **Confirmado**, igual
   ao 4.0.
2. **Redis** (`redis:7`, redis-client 0.31.0):
   - `SUBSCRIBE` mandado de outra fiber enquanto a leitora espera em
     `next_event`: 51 confirmações de 51, mensagens em ordem. **A escrita
     concorrente funcionou.** Muda a D16: a leitora espera sem prazo curto, e
     os `SUBSCRIBE`/`UNSUBSCRIBE` são escritos por quem pede, serializados
     entre si por um `Mutex`.
   - Na mesma prova, 17 de 50 mensagens publicadas logo depois do
     `SUBSCRIBE`, antes da confirmação, se perderam. Isso **confirma** que o
     `subscribe` só pode voltar depois da confirmação do Redis.
   - `CLIENT KILL TYPE pubsub`: a leitora levanta
     `RedisClient::ConnectionError` (EOFError) em ~3 ms, e o `next_event`
     seguinte também. Com o Redis parado, `PUBLISH` levanta `ConnectionError`
     na hora, e uma conexão nova levanta `CannotConnectError`.
3. **Fim do processo:** o que prendia o `Server#run` não era o cliente da
   prova. Cortar a fiber do corpo com `Fiber.scheduler.raise` deixa a task de
   conexão do Falcon parada em `Protocol::HTTP::Body::Writable#read`, porque
   a saída nunca é fechada. **Fechar o `stream` recebido no `call`** (no
   `ensure` do corpo, ou antes de cortar) faz o `run` voltar na hora.
   Consequências:
   - **task 9:** o `Boto::Stream#call` fecha o `io` no `ensure`, sempre;
   - **task 11:** o corte fecha o `io` do stream e depois levanta o
     `Async::Cancel` na fiber.
4. **Proxy do Vite** (6.3.5, a versão do template): dois eventos com 2 s
   entre eles chegam com o mesmo intervalo pelo proxy, com e sem
   `accept-encoding: gzip`. **Confirmado**, sem buffer. O Vite escuta em
   `localhost`, não em `127.0.0.1`, mas isso não muda o `boto run`, que já
   usa o proxy.
5. **Compressão no Falcon:** a cadeia de escrita do Falcon tem um
   `Protocol::HTTP::Body::Deflate`; com `accept-encoding: gzip`, o primeiro
   evento ainda chega na hora (o flush é por escrita).

## Tasks

### 1. Provas que faltam (sessão principal, não no Haiku)

- **Objetivo:** resolver os pontos em aberto da §19 antes de escrever código:
  1. **Ruby 3.4** (imagem `ruby:3.4` no Docker): `Thread::Queue#pop`,
     `pop(timeout:)` e `close` no reactor do Async, como na prova feita no
     4.0.
  2. **Redis** (imagem `redis:7` no Docker):
     - `SUBSCRIBE` mandado de uma fiber enquanto outra está em
       `next_event`: é seguro? A resposta decide a D16.
     - O que o `next_event` levanta, e quando, ao derrubar o Redis.
  3. **Fim do processo:** depois de cortar a fiber do corpo com
     `Fiber.scheduler.raise`, o `Server#run` volta? Isolar se o que prendeu
     na prova foi o cliente HTTP.
  4. **Proxy do Vite:** um evento SSE atravessa o proxy de
     `vite.config.ts` sem esperar o fim da resposta.
- **Arquivos:** nenhum no repositório; os scripts ficam no scratchpad.
- **Resultado:** uma seção "Provas da task 1" neste plano, com o que se
  confirmou. Se algo contrariar a 0044 (ex.: `Thread::Queue` no 3.4), o plano
  para e volta para revisão.

### 2. `Message` e `Subscription`

- **Objetivo:** a fila de uma inscrição.
  - `Subscription.new(channels:, queue_size:, on_close:)`.
  - `#push(message)` (interno do store): fecha com `:overflow` se a fila
    estiver cheia (`size >= queue_size`); nunca bloqueia.
  - `#pop(timeout:)`: devolve uma mensagem, `nil` no prazo ou `nil`
    fechada; `closed?` separa os dois casos.
  - `#each(idle: nil, idle_every: nil)`: entrega até fechar e chama `idle`
    a cada `idle_every` segundos sem mensagem (gancho do heartbeat).
  - `#close(reason = :closed)`: idempotente; fecha a `Thread::Queue`
    (acorda quem espera) e chama `on_close` uma vez.
  - `#close_reason` e `#channels` (congelado).
- **Arquivos:** `gems/boto-rb/lib/boto/pub_sub/message.rb`,
  `gems/boto-rb/lib/boto/pub_sub/subscription.rb` e os testes em
  `gems/boto-rb/test/boto/pub_sub/`.
- **Testes:**
  - ordem de entrega;
  - overflow fecha com `:overflow` e o publicador não espera;
  - `pop` com prazo;
  - `close` acorda um `pop` parado em outra fiber (com `Sync` do Async);
  - `each` chama `idle` no prazo;
  - `close` idempotente com `on_close` uma vez.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb && timeout 300 bundle exec rake test`.

### 3. `MemoryStore` e `PubSub.encode`

- **Objetivo:**
  - `Boto::PubSub` (módulo) com os erros e `encode`/`decode`. O dado vira
    JSON; `Boto::Model` vira `to_h`.
  - `MemoryStore`: mapa canal -> inscrições, protegido por `Mutex`.
    - `subscribe(channels, queue_size:)` devolve a `Subscription` já
      ativa;
    - `publish` decodifica uma vez e faz push em cada inscrição do canal;
    - `drain` recusa inscrições novas (`Unavailable`);
    - `stop` fecha todas com `:shutdown`;
    - `available?`.
- **Arquivos:** `gems/boto-rb/lib/boto/pub_sub.rb`,
  `gems/boto-rb/lib/boto/pub_sub/memory_store.rb`, testes.
- **Testes:**
  - vários assinantes num canal;
  - inscrição com dois canais recebe dos dois, com `message.channel` certo;
  - `close` tira do mapa (nenhum canal vazio sobra);
  - dado não serializável levanta no `publish`;
  - `Model` vira Hash;
  - `drain` e `stop`.
- **Depende de:** 2.
- **Comando:** como na task 2.

### 4. Plugin `:pubsub` e o store dividido na solution

- **Objetivo:**
  - `Boto::Plugins::PubSub < Boto::Plugin`, registrado como `:pubsub`, sem
    middleware (como o `:database`).
  - Opções:
    - `store:` (padrão: o `MemoryStore` da solution);
    - `on_publish_error:` (`:raise` ou `:log`, validado no boot).
  - `start`, `drain` e `stop` repassam ao store.
  - O `Boot` cria um `MemoryStore` por boot e o entrega a todo `:pubsub` sem
    `store:`.
- **Arquivos:** `gems/boto-rb/lib/boto/plugins/pub_sub.rb`,
  `gems/boto-rb/lib/boto/solution/boot.rb` (ou uma peça nova em
  `solution/boot/`, se o arquivo passar de 250 linhas) e testes.
- **Testes:**
  - dois projetos da mesma solution dividem o store;
  - `store:` explícito é usado;
  - `on_publish_error` inválido falha no boot;
  - ciclo de vida.
- **Depende de:** 3.
- **Comando:** como na task 2.

### 5. `publish` e `subscribe` no endpoint, operation e middleware

- **Objetivo:**
  - `publish(canal, evento, dado, id: nil)` e `subscribe(*canais)` privados
    em `Boto::ProjectApp` (endpoint e operation) e `Boto::Middleware`.
  - Os dois acham o `:pubsub` por `app.plugin(:pubsub)`; sem ele, levantam
    `NotConfigured` com o projeto e o arquivo onde ligar.
  - `publish` dentro de `transaction` (`Fiber[Concurrency::TRANSACTION_KEY]`)
    levanta um erro próprio.
  - `id` com CR, LF ou NUL, ou acima de 256 bytes: `ArgumentError`.
  - Store fora: `on_publish_error` decide entre levantar `Unavailable` e só
    contar.
  - O `subscribe` usa o `queue_size` do `app.streams` (task 8; até lá, 100).
  - **Registro no request:** a inscrição aberta num endpoint é anotada em
    `env["boto.subscriptions"]` (para a task 10 fechar as não adotadas).
- **Arquivos:**
  - `gems/boto-rb/lib/boto/solution/project_app.rb`;
  - `gems/boto-rb/lib/boto/middleware.rb`;
  - uma peça compartilhada `gems/boto-rb/lib/boto/pub_sub/helpers.rb`;
  - testes.
- **Testes:**
  - publicar numa operation chega a uma inscrição de outro projeto;
  - `NotConfigured` sem plugin;
  - erro dentro de transaction;
  - `id` inválido;
  - `on_publish_error: :log` não levanta.
- **Depende de:** 4.
- **Comando:** como na task 2.

### 6. DSL `events`

- **Objetivo:** `events nome: Schema, ...` em `Boto::Endpoint`.
  - Nomes `/\A[a-z][a-z0-9_]*\z/`, sem o prefixo `boto`.
  - Schemas válidos; pelo menos um evento.
  - Recusa junto com `returns` ou `body`, em qualquer ordem.
  - `events?` e `event_schemas` (Hash congelado).
  - O `EntryBuilder` leva os eventos para o `Entry`.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/endpoint/endpoint/dsl/events.rb`;
  - `endpoint/endpoint.rb` (extend);
  - `http/app/entry_builder.rb`;
  - testes.
- **Testes:** cada recusa com a mensagem; serializadores compilados no boot.
- **Depende de:** 1.
- **Comando:** como na task 2.

### 7. `LastEventId` e `Stream::Writer`

- **Objetivo:**
  - **`LastEventId.parse`:** só dígitos, sem zero à esquerda e até 18
    dígitos vira `Integer`; string válida (sem CR, LF ou NUL, até 256
    bytes) vira `String`; o resto vira `nil`.
  - **`Writer.new(io:, entry:, heartbeat:, deadline:, clock:, observer:, route:, last_id:)`:**
    - `emit(nome, dado, id: nil)` serializa pelo schema do evento e escreve
      `id:`, `event:` e `data:` (JSON numa linha) mais uma linha em branco;
    - `heartbeat` escreve `:\n\n`;
    - `forward(sub, after: nil)` usa o `each(idle:)` da task 2;
    - `close(reconnect: false)`;
    - `closed?` e `last_id`;
    - `finish` escreve `event: boto.end` quando o fim é normal;
    - o prazo do `max_duration` é conferido no `emit` e no `idle`.
  - Erro de escrita (`Protocol::HTTP::RemoteError`, `Errno::EPIPE`,
    `IOError`, pegos pelo nome da classe para o core não depender do
    protocol-http) vira fechamento `:client`.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/http/stream/last_event_id.rb`;
  - `gems/boto-rb/lib/boto/http/stream/writer.rb`;
  - testes com um `StringIO` falso que pode falhar.
- **Testes:**
  - formato exato;
  - evento não declarado;
  - schema remove campo não declarado;
  - `after:` com inteiros e com strings;
  - heartbeat;
  - `max_duration` com relógio falso;
  - falha de escrita vira `:client`;
  - `boto.end` só no fim normal.
- **Depende de:** 2 e 6.
- **Comando:** como na task 2.

### 8. `app.streams` e `Stream::Registry`

- **Objetivo:**
  - `app.streams heartbeat:, max_duration:, max_connections:, max_per_client:, queue_size:`
    com os padrões da §6, validados.
  - `Registry`:
    - `reserve(route, client_key)` devolve um ticket ou o motivo da recusa
      (`:max_connections`, `:max_per_client` ou `:draining`);
    - `attach(ticket, fiber, closer)`;
    - `release(ticket)`;
    - `drain!` fecha todos pelo `closer`;
    - `count` e `fibers`.
  - A chave do cliente é `env["boto.principal"]`, ou o IP do
    `Boto::ClientIp`.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/configuration/streams.rb`;
  - `configuration.rb`;
  - `gems/boto-rb/lib/boto/http/stream/registry.rb`;
  - testes.
- **Testes:**
  - os limites;
  - `release` idempotente;
  - `drain!` recusa novos e chama cada `closer` uma vez;
  - opções inválidas.
- **Depende de:** 1.
- **Comando:** como na task 2.

### 9. `Boto::Stream` (o corpo)

- **Objetivo:** `Stream.new(entry:, block:, subscriptions:, ticket:, registry:, writer_options:)`.
  - `call(io)`:
    - registra a fiber no `Registry`;
    - escreve `retry: 3000`;
    - roda o bloco com o `Writer`;
    - no fim normal, `finish`;
    - `StandardError` loga uma vez (pelo log do App, com a rota) e fecha
      `:error`;
    - erro de serialização também conta `serialization_failed`;
    - `ensure` chama `close`.
  - `close(reason)`: idempotente; fecha as inscrições, solta o ticket e
    avisa o observador.
  - Não responde a `each`.
- **Arquivos:** `gems/boto-rb/lib/boto/http/stream.rb` e testes.
- **Testes:**
  - nenhum detalhe da exceção no que foi escrito;
  - `close` antes de `call` (HEAD) solta tudo;
  - `respond_to?(:each)` é falso;
  - overflow da inscrição fecha com `:overflow`.
- **Depende de:** 7 e 8.
- **Comando:** como na task 2.

### 10. `stream` no endpoint e o App

- **Objetivo:**
  - `stream(*inscrições, &bloco)` no `Boto::Endpoint` devolve um marcador
    com o bloco e as inscrições adotadas.
  - No `App#run` de uma entrada com eventos:
    - o resultado precisa ser esse marcador (senão `OutputError`);
    - reserva no `Registry`: a recusa vira 503 ou 429 em JSON, com
      `Retry-After` no 503, e as inscrições fecham;
    - monta a tripla com os headers SSE e o `Boto::Stream`;
    - fecha as inscrições de `env["boto.subscriptions"]` não adotadas, em
      `ensure`, também quando o `call` levanta;
    - HEAD fecha o stream (o `App#call` troca o corpo por `[]`).
  - Entradas sem eventos não mudam (nenhuma alocação nova).
  - `App#drain!` chama `registry.drain!`.
  - `App#streams` expõe o `Registry`.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/endpoint/endpoint.rb`;
  - `http/app.rb`;
  - `http/app/response_builder.rb`;
  - `http/app/plugin_lifecycle.rb` se preciso;
  - testes em `test/boto/http/app/`.
- **Testes:**
  - `not_found` depois do `subscribe` deixa o store sem assinante;
  - headers;
  - 503 e 429;
  - HEAD;
  - endpoint com eventos sem `stream` dá 500;
  - **corrida:** um store de teste publica entre o `subscribe` e o snapshot,
    e o evento chega; com `after:`, a duplicata não;
  - `drain!` fecha um stream parado no `forward`.
- **Depende de:** 5 e 9.
- **Comando:** como na task 2, mais `ruby benchmarks/allocations.rb` sem
  mudança.

### 11. `Server#drain` com streams

- **Objetivo:**
  - O `drain` espera `app.streams.count` chegar a zero junto com o
    `RequestTracker`, no mesmo `shutdown_timeout`.
  - No fim do prazo, corta as fibers do `Registry` com
    `Fiber.scheduler.raise(fiber, Async::Cancel)`.
  - O `run` termina (conforme o resultado da task 1).
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/server.rb` e o teste do
  servidor.
- **Testes** (no Falcon de verdade):
  - stream no `forward` fecha e o `drain` volta antes do prazo;
  - stream num `sleep` longo é cortado no prazo;
  - stream novo durante o drain recebe 503;
  - o `run` volta.
- **Depende de:** 10.
- **Comando:** `cd gems/boto-rb-cli && timeout 300 bundle exec rake test`.

### 12. OpenAPI

- **Objetivo:**
  - Operação com eventos:
    - 200 `text/event-stream` com `oneOf` dos schemas;
    - `x-boto-events` (nome -> `$ref`);
    - 429 e 503 declarados.
  - O `operationId` não muda.
- **Arquivos:** `gems/boto-rb/lib/boto/openapi/operation.rb` e o teste.
- **Testes:** documento de um endpoint de eventos; os outros não mudam.
- **Depende de:** 6.
- **Comando:** como na task 2.

### 13. Observador de stream no core

- **Objetivo:**
  - `App#stream_observer=` com os métodos das "Peças compartilhadas" e um
    `NullObserver` padrão.
  - Chamado pelo `Stream`, pelo `Writer` e pelo `App` (recusas).
  - `opened` recebe `resumed:` quando havia `Last-Event-ID`.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/http/stream/null_observer.rb`;
  - `http/app.rb`;
  - pontos de chamada nas tasks 7, 9 e 10;
  - testes com um observador que grava.
- **Testes:** cada motivo chega ao observador uma vez.
- **Depende de:** 10.
- **Comando:** como na task 2.

### 14. Telemetria e painel

- **Objetivo:**
  - O `:telemetry` liga um observador no `start` e grava as séries da §14:
    - por rota: opened, resumed, rejected por motivo, closed por motivo,
      duração em histograma, eventos, falhas de serialização e de escrita,
      overflows;
    - por processo: `streams_open`.
  - As séries são pré-alocadas por rota e motivo (sem alocar por evento) e
    vão no lote ao gateway.
  - O gateway guarda as séries (memória e SQL) e mostra na rota.
  - A latência da rota continua sendo a do `app.call`.
- **Arquivos:**
  - `gems/boto-rb-telemetry/lib/boto/telemetry/metrics/` (série nova);
  - o agente;
  - o schema do lote do gateway;
  - `monitor/memory_store`, `sql_store`, `queries` e `assets/monitor`;
  - testes.
- **Divisão:** é grande, então vira 14a (telemetria e lote) e 14b (gateway e
  painel).
- **Testes:**
  - nenhuma alocação por evento depois da primeira chamada;
  - teste de contrato do lote com o agente real;
  - o painel mostra a série.
- **Depende de:** 13.
- **Comando:**
  `cd gems/boto-rb-telemetry && timeout 300 bundle exec rake test` e
  `cd gems/boto-rb-gateway && timeout 300 bundle exec rake test`.

### 15. `Boto::Redis::PubSubStore`

- **Objetivo:** §10.
  - Uma conexão de assinatura por processo, aberta no `start`.
  - A fiber leitora espera em `next_event` sem prazo curto e distribui às
    inscrições locais; quem pede escreve o `SUBSCRIBE` sob um `Mutex` (D16
    revista pela task 1).
  - `SUBSCRIBE` sob demanda, com confirmação e prazo; `UNSUBSCRIBE` no
    último assinante.
  - Prefixo `boto:pubsub:<solution>:`.
  - Publica por um pool separado.
  - Comportamento com o Redis fora:
    - fora na abertura: `Unavailable`;
    - queda: fecha todas as inscrições com `:pubsub` e reconecta com espera
      crescente;
    - `available?`.
  - `drain` e `stop` limpos.
  - `health_checks`, como o `:database`.
  - A URL nunca vai a log.
- **Arquivos:**
  - `gems/boto-rb-redis/lib/boto/redis/pub_sub_store.rb` e peças em
    `redis/pub_sub_store/` se passar de 250 linhas;
  - testes com o helper que pula sem Redis.
- **Divisão:** 15a (conexão, inscrição, distribuição, publicação) e 15b
  (queda, reconexão, stop).
- **Testes:**
  - dois processos (`fork`);
  - prefixo isola solutions;
  - Redis fora na abertura;
  - queda derruba as inscrições e a volta aceita novas (o teste derruba com
    `CLIENT KILL TYPE pubsub`);
  - `stop` sem conexão sobrando.
- **Depende de:** 4 e 1.
- **Comando:**
  `cd gems/boto-rb-redis && REDIS_URL=redis://127.0.0.1:6379/15 timeout 300 bundle exec rake test`
  (Redis no Docker).

### 16. Cliente TypeScript: `headers` como função

- **Objetivo:**
  - `createClient({ headers })` aceita `Record<string, string>` ou uma
    função (síncrona ou `Promise`).
  - O `request` resolve os headers a cada chamada.
  - O tipo `HeadersSource` é exportado.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/frontend/type_script_client.rb`;
  - o golden;
  - o teste.
- **Testes:**
  - golden;
  - `tsc --strict` (pulado sem `tsc`, como hoje).
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb-cli && timeout 300 bundle exec rake test`.

### 17. Cliente TypeScript: `events.ts`

- **Objetivo:** o arquivo gerado `src/api/boto/events.ts`, com:
  - o parser incremental da §16;
  - `openEventStream(...)` com `fetch`, reconexão, backoff com jitter,
    `Retry-After`, `Last-Event-ID`, `boto.end`, `stop()`, `AbortSignal`,
    `traceHeaders()` e `recordCall()`.
  - O `ClientSync` escreve o arquivo quando algum ref tem eventos (e o
    `boto client --check` confere).
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/frontend/type_script_events.rb`;
  - `frontend/client_sync.rb`;
  - testes;
  - um teste de runtime: compila com `tsc` e roda casos com `node --test`
    (pulado sem Node e `tsc`).
- **Testes:**
  - parser com o evento partido em todo ponto possível, vários eventos por
    chunk, UTF-8 partido, `\r\n` partido, BOM, comentários, `data` em várias
    linhas, `id` com NUL e `retry` inválido;
  - reconexão:
    - 5xx e erro de rede reconectam;
    - 4xx para e rejeita `done`;
    - 429 e 503 respeitam `Retry-After`;
    - backoff e jitter nos limites, com `Math.random` e relógio falsos;
    - `boto.end` não reconecta;
  - `stop()` e `AbortSignal` sem handler nem timer depois;
  - `headers` chamada a cada conexão.
- **Depende de:** 16.
- **Comando:** como na task 16.

### 18. Cliente TypeScript: `subscribe` nas operações

- **Objetivo:**
  - Para operação com `x-boto-events`, o cliente gera
    `nome.subscribe(params, handlers, options): Subscription`, com os
    handlers tipados pelos schemas de cada evento.
  - O `TypeScriptTypes` inclui os schemas dos eventos.
- **Arquivos:**
  - `frontend/type_script_operation.rb`;
  - `frontend/type_script_types.rb`;
  - golden e testes.
- **Testes:**
  - golden;
  - `tsc --strict` com um uso tipado (handler com tipo errado não compila).
- **Depende de:** 12 e 17.
- **Comando:** como na task 16.

### 19. Avisos do `boto check`

- **Objetivo:** dois avisos novos em `warnings/`:
  - endpoint com `events` num projeto sem `:pubsub`;
  - `:pubsub` sem `store:` em produção com `BOTO_PROCESSES`/`--processes`
    maior que 1.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/warnings/stream_pub_sub.rb`;
  - `warnings/memory_pub_sub.rb`;
  - `commands/check.rb`;
  - testes em `test/boto/cli/commands/check/`.
- **Testes:** cada aviso aparece e não falha o check.
- **Depende de:** 4 e 6.
- **Comando:** como na task 16.

### 20. Integração ponta a ponta

- **Objetivo:** testes no CLI com o `boto run` de uma solution gerada:
  - endpoint de eventos;
  - publish por outro request;
  - leitura pelo `async-http`;
  - pelo gateway em development;
  - 5 000 streams num processo, recebendo um evento e terminando no drain
    sem fiber sobrando.
- **Arquivos:** `gems/boto-rb-cli/test/boto/cli/integration/sse_test.rb` e o
  helper.
- **Testes:** os cenários acima.
- **Depende de:** 11 e 15.
- **Comando:** como na task 16.

### 21. Benchmark `sse` (sessão principal)

- **Objetivo:**
  - O cenário `sse` em `benchmarks/`, com as medidas da §18.
  - `hello` e `db` sem regressão.
  - Ajustar os padrões de `max_connections` e do prazo da leitora do Redis
    pelo que for medido, e registrar no README dos benchmarks.
- **Arquivos:**
  - `benchmarks/apps/boto/sse/`;
  - `benchmarks/support/scenarios.rb`;
  - `benchmarks/README.md`.
- **Depende de:** 20.
- **Comando:** a skill `benchmark`.

### 22. Fechamento

- CHANGELOG (Added; minor).
- README (seção de tempo real, garantias e limitações da §19).
- Marcar as propostas como implementadas e o plano como concluído.
- Skill `sync-claude-context`.

## Ordem e paralelismo

- **Linha principal:** 1 -> 2 -> 3 -> 4 -> 5 -> 10.
- **Em paralelo:**
  - 6 e 8 podem rodar depois de 1, junto com 2–5;
  - 7 começa quando 2 e 6 terminam;
  - 9 começa quando 7 e 8 terminam.
- **Depois de 10:** 11, 13 e 12 (esta só precisa da 6) em paralelo.
- **Cliente TS:** 16 e 17 em paralelo com o core.
- **Ramos independentes:**
  - 15 depois de 4;
  - 18 depois de 12 e 17;
  - 19 depois de 4 e 6.
- **Final:** 14 depois de 13; 20 depois de 11 e 15; 21 e 22 por último.

## Critérios de pronto

Os da §21 da 0044, mais:

- a suíte de todas as gems verde com YJIT ligado e desligado;
- `benchmarks/allocations.rb` sem mudança nos cenários atuais.

## Resultado (2026-12-03)

Todas as tasks entregues. Desvios e pendências:

- **Correções no caminho:** o `Stream#close` chamado pelo Falcon enquanto o
  bloco roda não solta mais a vaga (senão o drain não cortava o stream), e o
  observador só recebe `closed` de um stream que abriu. `events` também
  recusa `status`, porque o stream sempre responde 200.
- **Chave do limite por cliente:** o principal ou, sem ele, o IP pela regra do
  `:rate_limit` do projeto (sem ele, as redes privadas contam como proxies).
- **Telemetria:** as métricas `pubsub_*` da §14 da 0044 (publicações, falhas,
  inscrições, quedas e reconexões) ficaram de fora: as stores não têm gancho
  para medir. A recusa com motivo `:pubsub` também não chega ao observador:
  o `Unavailable` do `subscribe` vira 503 pela fronteira de erro do endpoint.
- **Benchmark:** o cenário `sse` mede um processo com o store em memória;
  vários processos com Redis, o `subscribe` de canal novo no Redis e a
  recuperação depois de derrubar o Redis não foram medidos.
- **Cliente TypeScript:** o `done` rejeita com `EventStreamError`, não com
  `BotoApiError`, e o cliente gerado faz `handlers as EventHandlers`.
