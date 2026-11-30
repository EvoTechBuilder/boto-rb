# Plano: async por padrão

Status: concluído (2026-11-30)

Proposta aprovada: [0031](../proposals/0031-async-by-default.md).

## Objetivo

Produção usa todos os núcleos (N processos com fork), o request ganha
`concurrently` (o `Promise.all` do Boto), o `:health` roda em fibers e o
código bloqueante é avisado no dev e no `boto check`.

## Fora de escopo

Adaptador Puma, cliente HTTP async próprio, cancelamento dos blocos do
`concurrently` quando um falha, `allSettled`/`race`.

## Ajustes de estrutura em relação à proposta

- **Sem separar carregamento e `start` no `Boot`.** O principal faz o boot
  completo (valida tudo, inclusive conexões), roda `app.stop` em cada app e
  só então faz o fork; cada worker roda `app.start` de novo. O `App#start`
  e o `#stop` já são idempotentes, e os plugins já sabem reabrir conexões.
- **Supervisor próprio no lugar do `async-container`.** O `stop` do
  container manda `INT` e depois `TERM`; no Ctrl-C o worker também recebe o
  `INT` do terminal e trataria como sinal repetido, cortando o drain. O
  `WorkerPool` repassa um único `TERM`, e o worker ignora o `INT`.
- **O aviso de reactor bloqueado não cita a rota.** O atraso é medido pela
  fiber do monitor, que não sabe qual request segurou o reactor; com vários
  requests em andamento, a rota seria um palpite. A mensagem cita o projeto e
  o tempo.

## Tasks

Comando de teste (com e sem `RUBY_YJIT_ENABLE=1`):
`cd gems/<gem> && rtk bypass bundle exec rake test`

### 1. `Boto::Concurrency` e `concurrently`

- **Arquivos:** `gems/boto-rb/lib/boto/concurrency.rb` (com
  `Concurrency::Timeout`, `Concurrency::TransactionError` e
  `TRANSACTION_KEY = :"boto.transaction"`), `gems/boto-rb/lib/boto.rb`
  (`Boto.concurrently`), `gems/boto-rb/lib/boto/project_app.rb` (helper de
  instância `concurrently`, que vale para `Endpoint` e `Operation`),
  `gems/boto-rb/lib/boto/middleware.rb` (mesmo helper), testes em
  `gems/boto-rb/test/boto/concurrency_test.rb` e nos testes de endpoint,
  operation e middleware.
- **O quê:** `Concurrency.run(callables, timeout: nil)`:
  - `TransactionError` se `Fiber[TRANSACTION_KEY]` estiver ligado;
  - sem `Fiber.scheduler`: `callables.map(&:call)` (erros sobem direto);
  - com scheduler: um `Fiber.schedule` por bloco, cada um empurra
    `[index, :ok | :error, valor]` numa `Thread::Queue`; o chamador faz `pop`
    N vezes com o prazo restante (`pop(timeout:)`); prazo estourado levanta
    `Timeout`; depois de todos, levanta o primeiro erro pela ordem dos blocos
    ou devolve os valores na ordem.
  - Sem gem nova no core; os testes usam `Async` (já no bundle pelo
    `falcon`).
- **Testes:** ordem dos resultados; sem scheduler roda em sequência; com
  `Async`, dois `sleep 0.1` terminam em menos de 0,18 s; primeiro erro pela
  ordem mesmo quando o segundo falha antes; espera os outros antes de
  levantar; `timeout:` levanta `Timeout`; `TransactionError` com a chave
  ligada; lista vazia devolve `[]`; helper em endpoint, operation e
  middleware.
- **Depende de:** nada.

### 2. `:health` em fibers

- **Arquivos:** `gems/boto-rb/lib/boto/plugins/health.rb` e o teste dele.
- **O quê:** com `Fiber.scheduler`, cada check roda num `Fiber.schedule` que
  empurra `[nome, status]` numa `Thread::Queue`; o `pop(timeout:)` usa o
  prazo compartilhado; quem não respondeu a tempo vira `fail` com o log de
  hoje. Sem scheduler, as threads de hoje continuam.
- **Testes:** os testes atuais de health sem scheduler; dentro de `Async`:
  checks em paralelo (dois de 0,1 s em menos de 0,18 s), check que estoura o
  prazo vira `fail` e loga, check que levanta vira `fail`.
- **Depende de:** 1 (reusa o padrão, não o código).

### 3. Transação marca a fiber

- **Arquivos:** `gems/boto-rb-data/lib/boto/repository/writing.rb` e o teste.
- **O quê:** `transaction` guarda o valor anterior de
  `Fiber[Boto::Concurrency::TRANSACTION_KEY]`, liga a chave durante o bloco e
  restaura no `ensure` (transação aninhada continua ligada).
- **Testes:** chave ligada dentro, restaurada depois (inclusive com erro);
  `concurrently` dentro de `transaction` levanta `TransactionError`.
- **Depende de:** 1.

### 4. Número de processos

- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/support/process_count.rb`,
  `gems/boto-rb-cli/lib/boto/cli/commands/run.rb` e `deploy.rb` (opção
  `--processes N|auto`), testes.
- **O quê:** `ProcessCount.resolve(option:, env:, env_name:, reloading:,
  processor_count:)`: a opção vence `BOTO_PROCESSES`; `auto` usa
  `processor_count` (padrão `Etc.nprocessors`); com reload sempre 1; padrão
  `1` no `boto run` e `auto` no `boto deploy`; inválido (`0`, `-1`, `abc`)
  levanta `Error` com a mensagem. O `deploy` repassa `--processes` ao `run`.
- **Testes:** cada regra acima; help do `run` e do `deploy` cita a opção.
- **Depende de:** nada.

### 5. Servidor com listener aberto antes do fork

- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/support/server.rb` e o teste.
- **O quê:** `Server#bind` abre os listeners de todas as portas fora do
  reactor e guarda; `#run` usa os já abertos quando existirem (sem mudança
  para quem não chama `bind`).
- **Testes:** `bind` + `run` atende na porta; sem `bind`, comportamento
  atual; drain fecha os listeners abertos pelo `bind`.
- **Depende de:** nada.

### 6. Workers com fork

- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/support/worker_pool.rb`,
  `gems/boto-rb-cli/lib/boto/cli/commands/run.rb`, testes.
- **O quê:** com N > 1, o `run` faz o boot, `server.bind`, `app.stop` em cada
  app e entrega ao `WorkerPool` (supervisor próprio com `fork`, injetável
  por `worker_pool_factory:`). Cada worker: `app.start`, `server.run` com o
  `ShutdownSignal` só de `TERM` (ignora o `INT`). O principal: reinicia
  worker morto, repassa um `TERM` no `TERM`/`INT` e espera o drain até
  `shutdown_timeout + drain_delay`. Com N = 1, nada muda.
- **Testes:** com dublê de container: N workers, `stop` antes do fork e
  `start` dentro do worker, repasse do sinal; com fork real (marcado para
  pular no Windows): dois PIDs respondem na mesma porta e o `TERM` termina
  com status 0.
- **Depende de:** 4 e 5.

### 7. Aviso de reactor bloqueado

- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/support/reactor_monitor.rb`,
  `server.rb` (sobe o monitor quando recebe um), `run.rb` (liga em
  development), testes.
- **O quê:** uma fiber que dorme 50 ms e mede o atraso com o relógio
  injetado; atraso acima de 100 ms escreve
  `[boto] <projeto>: the reactor was blocked for N ms ...` no `err`.
- **Testes:** com relógio e `sleep` injetados: sem atraso, nada; com atraso,
  uma linha; fora de development, o `run` não liga o monitor.
- **Depende de:** 5 (mexe em `server.rb`).

### 8. Driver bloqueante no `boto check`

- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/support/blocking_gems.rb`,
  `gems/boto-rb-cli/lib/boto/cli/commands/check.rb`, testes.
- **O quê:** lê o `Gemfile.lock` (`Bundler::LockfileParser`) e avisa (sem
  falhar) para cada gem de `BLOCKING_GEMS = { "mysql2" => "trilogy" }`.
- **Testes:** lock com `mysql2` avisa com a alternativa e o status não muda;
  sem lock ou sem a gem, nada.
- **Depende de:** nada.

### 9. Benchmark, docs e CHANGELOG

- **Arquivos:** `benchmarks/` (cenário de IO: endpoint com duas esperas de
  20 ms, sequencial x `concurrently`), `README.md` (seção de async:
  `concurrently`, processos, drivers), `CHANGELOG.md` (Added/Changed e o
  aviso do store `:memory` por worker),
  `gems/boto-rb-cli/templates/solution/AGENTS.md.erb` (`concurrently` e
  "não bloqueie o reactor").
- **Depende de:** 1 a 8.

## Ordem

- Em paralelo: 1, 4, 5 e 8.
- Depois: 2 e 3 (de 1); 6 (de 4 e 5); 7 (de 5, depois do 6 por causa do
  `run.rb`).
- Por último: 9, E2E (`boto deploy --processes 2`), suíte completa,
  benchmark, `sync-claude-context`.
