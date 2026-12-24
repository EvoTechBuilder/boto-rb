# Plano: WebSocket no endpoint

Status: concluído (2026-12-21). Suíte completa verde com YJIT ligado e
desligado; nenhuma alocação a mais por request comum e req/s dentro do ruído.
O servidor real mostrou um defeito, corrigido: fechar com bytes por ler mandava
um RST que apagava o código de fechamento. Proposta:
[0080](../proposals/0080-websocket.md).

## Objetivo

Um endpoint do Boto abre um WebSocket com `socket receives:, sends:` e
`connect`, com autenticação, limites, drain, OpenAPI e cliente TypeScript.
Sai na 3.2.0.

## Fora de escopo

- Transporte WebSocket das views (`app.web transport:`).
- Mensagens binárias, compressão, presença e confirmação por mensagem.
- Contador de mensagens recebidas no monitor.
- WebSocket sobre HTTP/2 (RFC 8441) e em outro servidor que não o Falcon.
- O bump de versão, que fica para a skill `release`.

## Grupos de execução

As tasks de um grupo não dividem arquivos e rodam em paralelo.

| Grupo | Tasks |
|---|---|
| A | 1 (feita na sessão principal; decide se o plano segue) |
| B | 2, 3, 4, 5 |
| C | 6 |
| D | 7 |
| E | 8, 9, 13, 14 |
| F | 10 |
| G | 11 |
| H | 12 |
| I | 15 |

## Tasks

### 1. Prova da gem, do navegador e do Vite

Feita na sessão principal, porque instala uma gem e decide o resto.

- **Objetivo:** responder o que a 0080 deixou como "não verificado".
  - API da `protocol-websocket` 0.21.x: ler e escrever frames sobre o
    `Protocol::HTTP::Body::Stream`; se ela confere máscara e UTF-8, se o
    limite de tamanho vale antes de alocar e se soma os fragmentos, e quem
    responde ao ping.
  - Tempo e alocação por mensagem de 100 bytes e de 64 KiB.
  - Um navegador real: `101`, o subprotocolo, `Origin` e o `fetch` depois da
    recusa.
  - `ws: true` e `rewriteWsOrigin: true` no Vite 8.4.1, com `changeOrigin`.
- **Arquivos:** prova em `spikes/websocket/` (fora do git); a inflexão
  `websocket` no `Boto::INFLECTIONS`;
  `gems/boto-rb/boto-rb.gemspec`, `Gemfile.lock` e `benchmarks/Gemfile.lock`
  (mantendo a plataforma `ruby`); a tabela "O que foi verificado" da 0080.
- **Pronto quando:** cada item tem resultado na 0080. O que a gem não conferir
  entra no brief da task 5. Se algo derrubar uma decisão aprovada, o plano para
  e a proposta volta para revisão.
- **Dependências:** nenhuma.
- **Resultado (2026-12-21):** nenhuma decisão caiu. A `Connection` da gem não
  serve; a task 5 ganhou o `Frames`, sobre o `Framer`.

### 2. `app.sockets`

- **Objetivo:** `app.sockets origins:, max_message_size:, messages_per_second:`,
  no molde do `app.streams`: sem opções devolve os `Settings`, e uma chamada
  muda só o que cita. Padrões: `[]`, `64 * 1024` e `50`. Cada origem é
  `esquema://host[:porta]`, `http` ou `https`, sem caminho, guardada em
  minúsculas e sem a porta padrão; `"*"` levanta `ArgumentError` com mensagem
  própria.
- **Arquivos:** criar `gems/boto-rb/lib/boto/configuration/sockets.rb`; alterar
  `gems/boto-rb/lib/boto/configuration.rb`.
- **Testes:** `gems/boto-rb/test/boto/configuration/sockets_test.rb`: padrões,
  mescla, cada opção inválida, `"*"`, normalização, recusa depois do build.
- **Dependências:** 1.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 3. DSL `socket` e `connect`

- **Objetivo:**
  - `socket receives:, sends: {}` guarda um `Boto::WebSocket::Contract`
    (`receives`, `sends`, congelados); `socket?` e `socket_contract` leem.
  - Nomes e schemas com as regras do `events` (reaproveitar `declare_event`).
  - Conflito com `events`, `returns`, `body`, `status` e `redirects`, em
    qualquer ordem de declaração. Verbo diferente de `get` falha no `compile!`,
    que também compila os schemas.
  - `connect(*inscrições) { |socket| }` devolve `Boto::WebSocket::Pending`,
    subclasse de `Boto::Stream::Pending`, para o `EndpointRunner` já reconhecer
    as inscrições adotadas.
- **Arquivos:** criar `endpoint/endpoint/dsl/socket.rb`,
  `websocket/contract.rb` e `websocket/pending.rb`; alterar
  `endpoint/endpoint.rb` e `endpoint/endpoint/dsl/{events,params,responses}.rb`
  (tudo em `gems/boto-rb/lib/boto/`), e `"websocket" => "WebSocket"` no
  `Boto::INFLECTIONS`, para o Zeitwerk achar a constante. As tasks 4 e 5, que
  rodam em paralelo, dependem dessa linha: ela entra antes, na task 1.
- **Testes:** `gems/boto-rb/test/boto/endpoint/socket_test.rb`: contrato, cada
  conflito nas duas ordens, verbo, nome reservado, `connect` sem bloco.
- **Dependências:** 1.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 4. Handshake, origem e token

- **Objetivo:** três objetos puros, sem ligação com o `App`.
  - `Handshake.check!(env)`: exige `GET`, `websocket` em `rack.protocol`,
    versão 13 e chave de 16 bytes em base64; senão, `426` com `Upgrade` e
    `Sec-WebSocket-Version: 13` (chave inválida é `400`).
    `Handshake.headers(env)` devolve `rack.protocol`, o accept e, se o cliente
    ofereceu, o subprotocolo `boto.v1`.
  - `OriginCheck#check!(env)`: a conta do `Csrf#cross_site?` (`base_url` do
    request), só com `Origin`, mais as origens permitidas; `403`. `Origin: null`
    é recusado.
  - `SubprotocolToken.apply(env)`: `boto.bearer.<base64url>` vira
    `HTTP_AUTHORIZATION`, só quando ele não existe. Base64 inválido ou token
    com caractere de controle é ignorado.
- **Arquivos:** criar `websocket/{handshake,origin_check,subprotocol_token}.rb`;
  alterar `http/error.rb` (`UpgradeRequired`).
- **Testes:** um arquivo por classe em `gems/boto-rb/test/boto/websocket/`, com
  o vetor do RFC 6455 (`dGhlIHNhbXBsZSBub25jZQ==` dá
  `s3pPLMBiTxaQ9kYGzzhZRbK+xOo=`), `X-Forwarded-Proto` e o token nunca presente
  nos headers da resposta.
- **Dependências:** 1.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 5. `Socket`: o objeto do bloco

- **Objetivo:** `each`, `emit`, `relay`, `close` e `closed?` sobre um `Frames`
  recebido por argumento (nos testes, um dublê).
  - `Frames` usa o `Framer` da gem: exige máscara, soma os fragmentos, confere
    UTF-8, responde ping e close, limita frames por segundo e escreve sob um
    `Mutex`.
  - `each` faz o parse, confere o evento, coage pelo schema e entrega um
    `Boto::WebSocket::Message` (`event`, `data`, `id`). Evento não declarado ou
    dado inválido manda `boto.error` com os `errors` e segue.
  - Fechamentos 1000, 1001, 1002, 1003, 1007, 1008, 1009, 1011 e 1013 da 0080, e os
    limites `max_message_size` (soma dos fragmentos) e `messages_per_second`,
    com relógio injetado.
  - `emit` serializa pelo schema. Dado fora do schema levanta erro.
  - `relay(inscrição, after:)` roda num `Fiber.schedule` e volta na hora;
    ignora eventos não declarados e `id <= after`; fila cheia ou pub/sub fora
    fecha com 1013.
  - Cada escrita confere `max_duration`, como o `Writer`.
- **Arquivos:** criar `websocket/{frames,socket,message}.rb`.
- **Testes:** `gems/boto-rb/test/boto/websocket/{socket,frames}_test.rb`, mais
  `socket_allocation_test.rb` com o teto de objetos por mensagem medido na
  task 1.
- **Dependências:** 1.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 6. `Connection` (corpo Rack) e `TestSocket`

- **Objetivo:**
  - `Connection#call(io)` e `#close`, no molde do `Boto::Stream`: entra no
    `Registry` com `attach`, abre os frames, roda uma fiber de ping a cada
    `heartbeat`, chama o bloco e fecha tudo no `ensure` (inscrições, vaga, ping
    e `io`), uma vez só. `Async::Cancel` passa adiante.
  - Avisa o observador com os motivos que ele já conhece: `end`, `client`,
    `max_duration`, `shutdown`, `overflow`, `pubsub` e `error` (este também
    para 1003, 1007, 1008 e 1009).
  - O drain fecha com 1001 e acorda a leitura.
  - `TestSocket.new(Endpoint, receives: [])`, `#run(pending)` e `#sent`, sem
    servidor nem reactor; o `relay` entrega o que já está na fila.
- **Arquivos:** criar `websocket/{connection,test_socket}.rb`.
- **Testes:** `connection_test.rb` e `test_socket_test.rb`: bloco que termina,
  que levanta (1011, log sem vazar a mensagem ao cliente), cliente que some,
  drain antes e depois do `attach`, `close` repetido.
- **Dependências:** 3, 5.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 7. Ligação no `App`

- **Objetivo:** a ordem do request é origem (403), token, `:auth`, params,
  `rate_limit` e `authorize`, upgrade (426), `call`, vaga (503/429), `101`.
  - `Entry` ganha `socket`. O `EntryBuilder` monta sempre um `handler` para
    endpoint com `socket`, com a origem e o token por fora dos plugins, e um
    `guard` que confere o handshake por último.
  - `SocketResponse` reserva a vaga no `Registry` do `StreamResponse` (as
    recusas são as mesmas, sem repetir código) e devolve a tripla com a
    `Connection`.
  - O `EndpointRunner` chama o `SocketResponse` quando `entry.socket`.
    Endpoint com `socket` que não devolve `connect` é `OutputError`.
  - `call_endpoint` e a view recusam endpoint com `socket`, como fazem com
    `events`.
  - O `Boot` passa `sockets: config.sockets` ao `App`.
- **Arquivos:** criar `http/app/socket_response.rb`; alterar `http/app.rb`,
  `http/app/{entry_builder,endpoint_runner,endpoint_catalog,in_process_call,stream_response}.rb`
  e `solution/boot.rb`.
- **Testes:** `gems/boto-rb/test/boto/http/app/socket_endpoint_test.rb`: cada
  passo da ordem acima, 404 do `call` antes do upgrade com a inscrição fechada,
  `skip :auth`, cookie no `101`, vagas somadas com o SSE.
- **Dependências:** 2, 3, 4, 6.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`, e a skill
  `benchmark` antes e depois (feita na revisão): um endpoint comum não aloca
  nada a mais.

### 8. Servidor real

- **Objetivo:** provar com o `Boto::CLI::Server` e `boto run`: eco, 404 em
  HTTP, ping que mantém viva uma conexão calada além do `--io-timeout`, cliente
  sem pong cortado, drain que espera e corta, vaga devolvida, pub/sub entre
  duas conexões, WebSocket atrás do gateway e o `:auth` com `:bearer` e `:jwt`
  pelo subprotocolo (com o token fora do log do `:telemetry`).
- **Arquivos:** criar `gems/boto-rb-cli/test/boto/cli/server_sockets_test.rb`,
  `gems/boto-rb-cli/test/boto/cli/integration/websocket_test.rb` e
  `gems/boto-rb-cli/test/support/websocket_client.rb`. Nenhum arquivo de `lib/`:
  um defeito encontrado volta para a task de origem.
- **Dependências:** 7.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 9. OpenAPI

- **Objetivo:** resposta `101`, `x-boto-socket` com `receives` e `sends` por
  `$ref`, os schemas em `components` e os erros 403, 426, 429 e 503.
- **Arquivos:** criar `gems/boto-rb/lib/boto/openapi/socket.rb`; alterar
  `openapi/operation.rb` e o ponto que coleta os schemas de `events`.
- **Testes:** `gems/boto-rb/test/boto/openapi/socket_test.rb`; o documento de um
  projeto sem `socket` não muda.
- **Dependências:** 7.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 10. `sockets.ts`

- **Objetivo:** o arquivo `src/api/boto/sockets.ts`, no molde do `events.ts`:
  `openSocket(request, handlers, options, runtime)` com `send`, `stop` e
  `done`; token no subprotocolo; erro que cita os headers que não podem ir;
  backoff com jitter; reconexão conforme a tabela de códigos; `onInvalid` para
  `boto.error`; `fetch` de diagnóstico quando a conexão nem abre (426, 429 e
  5xx tentam de novo, outro 4xx rejeita o `done`).
- **Arquivos:** criar
  `gems/boto-rb-cli/lib/boto/cli/frontend/type_script_sockets.rb`; alterar
  `frontend/client_sync.rb`.
- **Testes:** `type_script_sockets_test.rb` e
  `test/fixtures/type_script/sockets.test.mjs`, com `WebSocket`, `fetch` e
  relógio falsos.
- **Dependências:** 7, 9.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 11. `connect` no cliente gerado

- **Objetivo:** uma operação com `x-boto-socket` ganha
  `connect(params, handlers, options)` com `send` tipado por evento, no lugar
  do método de request. Só uma ref com `socket` importa o `sockets.ts`.
- **Arquivos:** alterar `frontend/type_script_operation.rb` e
  `frontend/type_script_client.rb`.
- **Testes:** `type_script_connect_test.rb`, com fixtures próprias e
  verificação de tipos como em `type_script_subscribe_test.rb`; os clientes sem
  `socket` não mudam.
- **Dependências:** 10.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 12. Vite e navegador real

- **Objetivo:** `ws: true` e `rewriteWsOrigin: true` no proxy do template e dos
  dois exemplos com spa, e a prova do cliente gerado num navegador, direto pelo
  Vite e pelo gateway: conectar, trocar mensagens, derrubar o servidor e
  reconectar, e um 403 chegar no `done`.
- **Arquivos:** `gems/boto-rb-cli/templates/spa/vite.config.ts`,
  `examples/helpdesk/apps/console/vite.config.ts`,
  `examples/taskboard/apps/board/vite.config.ts` e
  `gems/boto-rb-cli/test/boto/cli/commands/add/spa_test.rb`. A prova no
  navegador é feita na sessão principal.
- **Dependências:** 8, 11.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 13. Painel

- **Objetivo:** um app que só tem `socket` também mostra a aba Streams. O selo
  próprio saiu do escopo: o `stream` vem das conexões medidas, então já aparece.
- **Arquivos:** `gems/boto-rb-management-ui/lib/boto/management_ui/app_traits.rb`.
- **Testes:** os que já cobrem o `streams?` e o selo, com um app só de `socket`.
- **Dependências:** 7.
- **Comando:** `cd gems/boto-rb-management-ui && bundle exec rake test`.

### 14. Benchmark

- **Objetivo:** `benchmarks/websocket.rb`, no molde do `sse.rb`: memória por
  conexão parada, ecos por segundo e p99 de entrega num canal com muitos
  inscritos. Fora da CI.
- **Arquivos:** criar `benchmarks/websocket.rb` e
  `benchmarks/apps/boto/websocket.ru`; alterar `benchmarks/README.md`.
- **Pronto quando:** os números estão no README. Se a memória por conexão
  passar muito dos 110 KiB do SSE, o padrão `max_connections` volta para
  discussão.
- **Dependências:** 7.

### 15. Documentação e fechamento

- **Objetivo:**
  - Site, nas duas línguas: `guide/real-time.md` (seção de WebSocket, quando
    usar cada um, tabela de códigos, ingress e segurança; sai o "WebSocket is
    left for later"), `guide/spa.md` (`connect` e as duas linhas do
    `vite.config.ts` para projetos existentes), `guide/testing.md`
    (`TestSocket`) e `reference/configuration.md` (`app.sockets`).
  - `CHANGELOG.md`, em "Unreleased".
  - Suíte completa com YJIT ligado e desligado, RuboCop e `benchmark`.
  - Plano e proposta marcados como concluídos, e a skill `sync-claude-context`.
- **Dependências:** todas.
- **Comando:** `bundle exec rake test && bundle exec rake rubocop`.

## Riscos

- **A gem não limitar o tamanho antes de alocar:** o limite passa para o nosso
  código, na leitura do cabeçalho do frame (task 5).
- **Desmascarar em Ruby ser lento em mensagens grandes:** a task 1 mede. O
  limite de 64 KiB já contém o pior caso.
- **`Fiber.schedule` sem reactor (testes):** o `TestSocket` não usa fibers.
