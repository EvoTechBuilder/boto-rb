# 0080: WebSocket no endpoint

Status: implementada (2026-12-21). Plano: [2026-12-21-websocket](../plans/2026-12-21-websocket.md).
Complementa a 0043 e a 0044 (SSE e pub/sub),
que deixaram o WebSocket para depois.

## Problema

O SSE cobre o servidor falando com o cliente. Quando o cliente também manda
mensagens com frequência (chat, "está digitando", cursores, edição
colaborativa), hoje cada mensagem é um `POST` separado: um request inteiro,
com autenticação e banco, por tecla ou movimento. Falta um canal de mão dupla
com o que o endpoint já dá: params tipados, `authorize`, schemas, OpenAPI,
cliente TypeScript, limites e drain.

O SSE continua sendo o recomendado quando só o servidor fala: reconecta com
`Last-Event-ID`, passa em qualquer proxy e é HTTP comum.

## O que foi verificado

Prova fora do repositório, com o `Boto::CLI::Server` (Ruby 4.0.10, falcon
0.57.0, async-http 0.105.0, protocol-rack 0.23.1) e um cliente TCP cru.

| Fato | Resultado |
| --- | --- |
| Handshake pelo contrato Rack 3 | O env traz `rack.protocol = ["websocket"]`. A resposta `[200, { "rack.protocol" => "websocket", "sec-websocket-accept" => ... }, corpo]` sai como `101 Switching Protocols`, sem `rack.hijack` nem adaptador do Falcon. |
| Recusa antes do upgrade | Uma tripla comum (403) sai como HTTP normal. |
| Ler e escrever ao mesmo tempo | Uma fiber lê e outra escreve no mesmo `Protocol::HTTP::Body::Stream`. |
| Cliente saiu | A leitura devolve `nil` na hora; no SSE isso só aparece na escrita seguinte. |
| Cliente calado | O `--io-timeout` corta a leitura com `IO::TimeoutError`: é preciso ping antes dele. |
| Shutdown | `Server#drain` devolve `true` com o socket aberto, o mesmo problema que o SSE tinha: a conexão precisa entrar no `Stream::Registry`. |

Verificado depois, na task 1 do plano (`protocol-websocket` 0.21.3, Vite 8.4.1
e o navegador do app):

| Fato | Resultado |
| --- | --- |
| Limite de tamanho | O `Framer` confere o tamanho no cabeçalho, antes de ler o corpo. O erro é sempre `ProtocolError` com código 1002; o 1009 fica com o nosso código. |
| O que a `Connection` da gem não faz | Não soma fragmentos, aceita frame sem máscara, manda a mensagem da exceção ao cliente e responde ao ping sem trava. Por isso o Boto usa só o `Framer` e os frames; a montagem da mensagem é do `Boto::WebSocket::Frames`. |
| Custo (YJIT) | Ler, desmascarar e fazer o parse: 1,1 µs e 16 objetos com 100 bytes; 49 µs e 16 objetos com 64 KiB. |
| Navegador | O `101` chega com o subprotocolo `boto.v1`; um handshake recusado vira 1006 sem status, e o `fetch` na mesma URL mostra o 403 ou o 426. Responder um subprotocolo que o cliente não ofereceu derruba a conexão. |
| Vite | Com `changeOrigin` e `ws: true`, a origem chega diferente do host; com `rewriteWsOrigin: true`, chega igual. |

Consequência: em development, atrás do proxy do Vite, a checagem de origem não
vê a origem real. Vale só ali; em produção o spa não passa pelo Vite.

## API pública

### Endpoint

```ruby
# apps/chat/src/endpoints/rooms/live.rb
class Chat::Rooms::Live < Boto::Endpoint
  get "/rooms/:id/live"
  param :id, Integer
  socket receives: { message: NewMessageSchema, typing: TypingSchema },
         sends:    { message: MessageSchema, typing: TypingSchema }
  authorize { |user, id:| Rooms.member?(id, user) }

  def call(id:)
    room = subscribe("rooms:#{id}")
    Rooms.find(id) or not_found            # ainda é HTTP: 404 em JSON

    connect(room) do |socket|
      socket.relay room                    # em segundo plano: canal -> cliente
      socket.each do |message|             # cliente -> servidor, uma por vez
        case message.event
        when :message then Messages::Post.call(room_id: id, data: message.data)
        when :typing  then publish("rooms:#{id}", :typing, message.data)
        end
      end
    end
  end
end
```

- **`socket receives:, sends:`** declara os eventos de cada direção e o schema
  de cada um, com as regras de nome do `events`. `sends:` é opcional. Só com
  `get`; não combina com `events`, `returns`, `body`, `status` nem
  `redirects` (erro no boot).
- **`connect(*inscrições) { |socket| ... }`** é o par do `stream`: tudo antes
  dele é HTTP normal, e as inscrições passadas fecham com a conexão. Quando o
  bloco termina, a conexão fecha com 1000.

| Método do `socket` | O que faz |
| --- | --- |
| `each { \|message\| }` | Entrega cada mensagem (`message.event`, `message.data`, já coagido pelo schema) até a conexão acabar. Uma por vez: um bloco lento segura a leitura, e o TCP segura o cliente. |
| `emit(nome, dado, id: nil)` | Serializa pelo schema de `sends:` e manda. Pode ser chamado de várias fibers. |
| `relay(inscrição, after: nil)` | Repassa as mensagens do canal numa fiber própria e **volta na hora**. O nome difere do `forward` do SSE de propósito, porque aquele não volta. |
| `close` / `closed?` | Fecha com 1000; diz se acabou. |

### Formato no fio

Frames de texto com JSON, iguais nas duas direções:

```json
{ "event": "message", "data": { "text": "oi" }, "id": 42 }
```

Uma mensagem que o cliente manda errada não derruba a conexão: ele recebe o
evento reservado `boto.error`, com o evento e os mesmos `errors` de um 422, e
o bloco não a vê.

| Código de fechamento | Quando | O cliente gerado reconecta? |
| --- | --- | --- |
| 1000 | o bloco terminou ou `close` | não |
| 1001 | shutdown ou `max_duration` | sim |
| 1002 | frame inválido (sem máscara, reservado) | não |
| 1003 | frame binário | não |
| 1007 | JSON malformado ou UTF-8 inválido | não |
| 1008 | mensagens demais por segundo | não |
| 1009 | mensagem acima de `max_message_size` | não |
| 1011 | erro no bloco (logado; o texto não vai ao cliente) | sim |
| 1013 | fila cheia ou pub/sub fora | sim |

### Limites: `config/app.rb`

```ruby
app.streams heartbeat: 15, max_connections: 1_000      # já existe, vale para os dois
app.sockets origins: %w[https://painel.loja.com],      # padrão: só a mesma origem
            max_message_size: 64 * 1024,
            messages_per_second: 50                    # por conexão
```

`heartbeat` (vira ping), `max_duration`, `max_connections`, `max_per_client` e
`queue_size` são os do `app.streams`, **somados**: SSE e WebSocket ocupam as
mesmas vagas. As recusas são as mesmas (503 e 429 com `Retry-After`).

### Cliente TypeScript (spa)

```ts
const live = chat.roomsLive.connect({ id: 7 }, {
  message: (message) => addMessage(message),
  typing: (who) => showTyping(who),
}, { onInvalid: ({ event, errors }) => showErrors(event, errors) });

live.send("message", { text: "oi" }); // tipado; false se a conexão não está aberta
live.done.catch(showError);           // recusa definitiva (401, 403, 404...)
live.stop();
```

- Fica em `src/api/boto/sockets.ts`, com o mesmo backoff do `events.ts`.
- `send` não guarda mensagens enquanto está desconectado: devolve `false`.
- O navegador esconde o status de um handshake recusado. Quando a conexão nem
  abre, o cliente repete a URL com um `fetch` comum. O endpoint responde na
  ordem normal, então um 401, 403 ou 422 encerra o `done` com o motivo, e um
  `426 Upgrade Required` quer dizer "acesso certo, tente de novo". Um 404
  vindo do `call` não aparece nessa consulta, porque o 426 sai antes dele.

### OpenAPI

Resposta `101` e a extensão `x-boto-socket: { receives: {...}, sends: {...} }`,
que o gerador do cliente lê.

### Testes do projeto

```ruby
socket = Boto::WebSocket::TestSocket.new(Chat::Rooms::Live, receives: [[:message, { text: "oi" }]])
socket.run(endpoint.call(id: 7))
socket.sent   # => [[:message, {...}]]
```

## Segurança

- **Origem (cross-site WebSocket hijacking):** o navegador não aplica CORS a
  WebSocket e manda os cookies, e o `:csrf` não olha `GET`. Por isso a checagem
  fica no core e está sempre ligada: `Origin` presente e diferente da do
  request (a mesma conta do `:csrf`) e fora de `origins:` é 403, antes do
  `:auth`. `"*"` é recusado no boot. Sem `Origin` (cliente que não é navegador),
  passa.
- **Token no navegador:** a API `WebSocket` não manda `Authorization`. O
  cliente gerado põe o token como subprotocolo
  (`boto.bearer.<base64url do token>`), técnica que o Kubernetes também usa.
  Só num endpoint com `socket`, e só sem `Authorization`, o core o copia para
  `HTTP_AUTHORIZATION` antes do `:auth`; os esquemas não mudam. O servidor
  responde sempre com `boto.v1`, nunca com o token. Na query string ele iria
  para os logs do ingress.
- **Outros headers** do `createClient({ headers })` não têm como ir no
  handshake: o `connect` levanta um erro que os cita, em vez de ignorá-los.
- **Autorização** vale na abertura; uma permissão revogada dura até
  `max_duration`, como no SSE.
- **Abuso:** tamanho conferido no cabeçalho do frame e na soma dos fragmentos,
  antes de alocar; `messages_per_second` por conexão; frame sem máscara é
  recusado. O `rate_limit` do endpoint conta só o handshake.
- **Sem `permessage-deflate`:** custa memória por conexão e abre a porta para
  bombas de compressão.

## Estrutura

Core (`gems/boto-rb`), com uma dependência nova: `protocol-websocket` (MIT, do
mesmo autor do Falcon), que cuida dos frames. O Falcon já traz a única
dependência dela, a `protocol-http`.

- `endpoint/endpoint/dsl/socket.rb`: a DSL; `endpoint.rb` ganha `connect`.
- `websocket/pending.rb`, `websocket/handshake.rb` (426, versão, chave, accept),
  `websocket/origin_check.rb`, `websocket/subprotocol_token.rb`.
- `websocket/frames.rb` (monta as mensagens sobre o `Framer` da gem).
- `websocket/connection.rb` (o corpo Rack, par do `Stream`),
  `websocket/socket.rb` (o objeto do bloco), `websocket/message.rb`,
  `websocket/test_socket.rb`.
- `http/app/socket_response.rb`: reserva a vaga no mesmo `Stream::Registry`.
- `configuration/sockets.rb` e `openapi/socket.rb`.

Outras gems:

- **`boto-rb-cli`:** `frontend/type_script_sockets.rb`, o `connect` em
  `type_script_operation.rb` e, no `vite.config.ts` do template,
  `ws: true` e `rewriteWsOrigin: true` no proxy.
- **`boto-rb-management-ui`:** a aba Streams também para um app só de
  `socket`. A rota mostra o selo `stream` que já existe: ele vem das conexões
  medidas no período, não da declaração, e um selo próprio pediria mudar o lote.
- **Sem mudança:** `Server` (o drain já soma o registro), `boto-rb-gateway`
  (chama o app no mesmo processo), `:pubsub` e a store Redis. O `:telemetry`
  recebe abertos, recusas, fechamentos, duração e eventos enviados pelo
  `stream_observer` que já existe; os fechamentos novos contam como `error`.

## Performance

- **No boot:** a origem e a cópia do token envolvem o `handler` do `Entry`, e
  a exigência de upgrade entra no `guard` dele. O caminho de um endpoint comum
  ganha só um teste de `nil` depois do `call`, ao lado do que o `events` já faz.
- **Por conexão:** a fiber da leitura, uma do ping e uma por `relay`.
- **Por mensagem:** um frame, um parse de JSON e a coerção do schema, com teste
  de alocação.
- **Benchmark novo** ao lado do `sse`: memória por conexão parada, eco por
  segundo e p99 de entrega. O padrão de 1 000 conexões é revisto com ele.

## Compatibilidade

Minor (**3.2.0**): só acrescenta. No CHANGELOG:

- `socket`, `connect`, `app.sockets` e a dependência `protocol-websocket`.
- O `boto client --check` acusa os spas até rodar `boto client` (arquivo novo).
- Um spa existente precisa das duas linhas do proxy no próprio
  `vite.config.ts`, que é do usuário.
- O ingress precisa repassar `Upgrade` e `Connection`, com timeout maior que o
  heartbeat. Entre o ingress e o Boto é HTTP/1.1; WebSocket sobre HTTP/2 (RFC
  8441) não é atendido.

## Testes planejados

- **DSL:** conflitos, nomes, verbo diferente de `get`.
- **Handshake:** sem upgrade (426), versão errada, chave inválida, 404 do
  `call` antes do upgrade.
- **Ataques:** origem alheia com cookie, origem permitida, `"*"` no boot, token
  no subprotocolo certo, errado e ausente, token nunca devolvido nem logado,
  frame sem máscara, mensagem gigante inteira e em fragmentos, rajada.
- **Conexão:** eco, `emit` concorrente sem frame intercalado, cada código de
  fechamento, ping mantendo viva, cliente que some, inscrições sempre fechadas.
- **Servidor real:** drain com socket aberto, vaga devolvida, limites somados
  com o SSE.
- **Cliente TypeScript** e um teste com navegador, pelo Vite e pelo gateway.

## Fase do roadmap

3.2.0, em cinco partes: (1) prova da gem, do Vite e do navegador, (2) core,
(3) OpenAPI e cliente, (4) benchmark, (5) site nas duas línguas.

## Fora de escopo

- **`app.web transport: :websocket`:** as views seguem com `POST` e SSE. Pede
  uma proposta própria, em cima desta.
- **Mensagens binárias, compressão e presença** (quem está na sala).
- **Confirmação por mensagem (ack):** quem precisa de resposta usa um `POST`.
- **Contador de mensagens recebidas no painel:** mexe no lote e nas tabelas do
  monitor; entra se fizer falta.

## Alternativas descartadas

- **Classe própria (`Boto::Channel`), como o Action Cable:** segundo modelo de
  rota, autenticação e testes para o que o endpoint já resolve.
- **Uma conexão multiplexando vários canais:** exige protocolo de inscrição e
  autorização por canal; o endpoint por conexão reaproveita o `authorize`.
- **`async-websocket`:** traz o `async-http` para o core e só acrescenta o
  handshake, que o `rack.protocol` já resolve.
- **Escrever o próprio leitor de frames:** fragmentação, máscara, UTF-8 e
  controle são fáceis de errar, e a entrada é hostil.
- **Gem separada (`boto-rb-websocket`):** a DSL, o `Entry`, o registro e o
  OpenAPI são do core; a gem seria só ganchos para dentro dele.
- **Reaproveitar as origens do `:cors`:** ligar CORS para leitura abriria
  também o WebSocket com cookie, sem ninguém pedir.

## Decisões para aprovar

1. `socket` e `connect` no `Boto::Endpoint`, com `relay` em segundo plano.
2. `protocol-websocket` como dependência do core.
3. Origem conferida sempre, com `app.sockets origins:`.
4. Token do navegador pelo subprotocolo.
5. Vagas e heartbeat compartilhados com o `app.streams`.
6. Transporte WebSocket das views fora desta versão.

## Emenda (2026-12-23): revisão antes da 3.2.0

Status: implementada em 2026-12-23. Onde esta emenda contradiz o texto acima, vale
ela.

### Defeitos encontrados, provados num servidor real

| Defeito | Prova | Correção |
| --- | --- | --- |
| Quem fica sem responder além do `--io-timeout` (notebook suspenso, rede fora) recebe **1000**; o cliente gerado entende "fim normal" e nunca reconecta | cliente Node congelado por 4 s, com timeout de 1 s: `close 1000` ao voltar | fecha com **1001**, e o cliente volta |
| `subscribe` chamado dentro do bloco do `connect` nunca é fechado | 5 conexões encerradas, 0 vagas ocupadas, 5 inscrições vivas | a conexão fecha todas as inscrições que o endpoint abriu, antes ou dentro do bloco. O `stream` do SSE tinha o mesmo vazamento e recebeu a mesma correção |

### Mudanças

1. **`messages_per_second` freia, não derruba.** O limite conta na leitura:
   com 20 mensagens por segundo e um bloco que demorou 3 s, as acumuladas
   passaram de 50 numa janela e a conexão caiu com 1008. Agora o servidor
   espera a próxima janela (até 1 s) antes de entregar a mensagem que passou
   do limite, e o TCP segura o cliente. O 1008 fica para o excesso de frames
   (10 vezes o limite), que só um cliente abusivo atinge.
2. **O upgrade é conferido depois do `call`.** A ordem passa a ser origem ->
   token -> `:auth` -> params -> `rate_limit`/`authorize` -> `call` ->
   handshake (426 ou 400) -> vaga (503/429) -> 101. O `GET` com que o cliente
   descobre o motivo de uma recusa passa a receber o 404 do `call`, e `done`
   rejeita em vez de tentar para sempre. Custo: um `GET` comum na rota executa
   o `call` antes do 426; as inscrições dele são fechadas na recusa.
3. **`socket.close(reconnect: true)`** fecha com 1001, e o cliente gerado
   volta passando de novo pelo `:auth` e pelo `authorize`. Par do
   `events.close(reconnect: true)`. Sem o argumento, segue 1000.
4. **Erro no bloco vai para o monitor, no WebSocket e no SSE.** O observer
   ganha `failed(route, error)`; o `:telemetry` o agrupa com os outros erros
   por classe e linha, sem `trace_id`. O log passa a ter o backtrace, como o
   de um 500. O cliente segue sem ver o texto.

### Só documentação

- **Retomada:** o que é publicado enquanto o cliente reconecta não chega. O
  guia mostra como recarregar o estado por um `GET` no `onOpen`, que dispara
  também a cada reconexão. Quem precisa de retomada automática usa o SSE.
- **Revogação:** o guia mostra como derrubar quem perdeu o acesso (um evento
  no canal do usuário e `socket.close(reconnect: true)`, que refaz o
  `authorize`) e o papel do `max_duration`.

### Exemplo

O `helpdesk` mostra quem está digitando num ticket, pelo socket; as
atualizações seguem no SSE. O smoke prova a entrega entre dois processos, pelo
Redis. Até a 3.2.0 sair, quem clona a `main` não consegue rodar o exemplo com
as gems publicadas. Até lá, o `Gemfile` do projeto `tickets` declara a
`protocol-websocket`, que o `boto-rb` 3.1.0 publicado ainda não puxa.

### Performance e compatibilidade

Nada muda no caminho de um endpoint comum. O freio só aloca quando o limite é
passado. Tudo entra na 3.2.0, junto com o `socket`, ainda não publicado; para
quem já usa SSE, a novidade é o backtrace no log e o erro no monitor.
