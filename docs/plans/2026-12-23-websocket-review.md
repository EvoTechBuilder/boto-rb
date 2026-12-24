# Plano: revisão do WebSocket antes da 3.2.0

Status: concluído em 2026-12-23. Proposta: emenda de 2026-12-23 da
[0080](../proposals/0080-websocket.md).

## Objetivo

Corrigir os dois defeitos da revisão e aplicar as quatro mudanças da emenda,
com documentação e um exemplo real.

## Fora de escopo

- Retomada automática por id e reautorização periódica.
- Código de fechamento escolhido pelo projeto.
- Contador de mensagens recebidas no monitor.
- O bump de versão, que fica para a skill `release`.

## Grupos de execução

| Grupo | Tasks |
|---|---|
| A | 1, 2, 3 |
| B | 4 |
| C | 5 |
| D | 6 |
| E | 7 |

## Tasks

Comando de teste, na pasta da gem: `bundle exec rake test`, com e sem
`RUBY_YJIT_ENABLE=1`; RuboCop nos arquivos tocados.

### 1. Fechamento e freio

- **Arquivos:** `gems/boto-rb/lib/boto/websocket/frames.rb`, `socket.rb`,
  `test_socket.rb` e os testes deles.
- **O que faz:** timeout e queda do cliente fecham com 1001; a mensagem acima
  do limite espera a próxima janela (relógio e espera injetáveis);
  `close(reconnect: false)`.
- **Testes:** limite passado entrega tudo, na ordem e sem fechar; excesso de
  frames segue 1008; `close(reconnect: true)` dá 1001; teste de alocação igual.

### 2. Upgrade depois do `call`

- **Arquivos:** `websocket/entrance.rb`, `http/app/socket_response.rb`,
  `http/app/entry_builder.rb` e os testes deles.
- **Testes:** `GET` comum com `not_found` no `call` dá 404; com sucesso, 426 e
  inscrições fechadas; 401, 403 e 422 seguem antes do `call`; nenhuma vaga
  ocupada na recusa.

### 3. Erro no monitor

- **Arquivos:** `http/stream/null_observer.rb`, `http/stream.rb` (core);
  `telemetry/metrics/streams.rb` e `plugins/telemetry.rb` (telemetria), com
  testes, e um teste de contrato no management-ui com o erro sem `trace_id`.
- **Testes:** o erro entra agrupado por classe e linha; o log tem o backtrace;
  o texto não vai ao cliente.

### 4. Inscrições e erro na conexão

- **Depende de:** 1, 2 e 3.
- **Arquivos:** `websocket/connection.rb`, `websocket/pending.rb`,
  `http/app/endpoint_runner.rb`, `http/stream.rb` e os testes deles.
- **Testes:** inscrição aberta no bloco fecha no fim normal, no erro e no
  drain, no WebSocket e no SSE; o erro do bloco chega ao observer.

### 5. Servidor real e cliente

- **Depende de:** 4.
- **Arquivos:** `gems/boto-rb-cli/test/boto/cli/server_sockets_test.rb` e
  `test/fixtures/type_script/sockets.test.mjs`. O `sockets.ts` só muda se um
  teste mostrar que precisa.
- **Testes:** cliente sem pong recebe 1001; bloco lento com cliente honesto não
  cai; o cliente gerado para com 404 e reconecta com 1001. O teste atual que
  espera 1008 numa rajada passa a usar excesso de frames.

### 6. Exemplo `helpdesk`

- **Depende de:** 5.
- **Arquivos:** em `examples/helpdesk`: endpoint, schema e teste em
  `apps/tickets`; a conversa em `apps/console/src`; cliente gerado;
  `script/smoke` e `README.md`.
- **Testes:** `bin/boto test`, `check`, `client --check`, `npm run build` e o
  smoke com dois processos no Redis; conferência no navegador.

### 7. Fechamento

- Site nas duas línguas (`real-time`, `spa`, `testing`, `configuration`),
  CHANGELOG, `CLAUDE.md`, suíte completa, benchmark `websocket` antes e depois.
