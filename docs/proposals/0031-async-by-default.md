# 0031: async por padrão

Status: **implementada**

## Problema

Boa parte do async já existe, mas não está completa:

- O Falcon atende cada request numa fiber, e o `:database` liga o
  `fiber_concurrency` do Sequel. IO feito por código Ruby comum (`pg`,
  `redis-client`, `Net::HTTP`, `sleep`) já cede a vez a outros requests.
- **Um processo só usa um núcleo.** O `boto deploy` sobe um reactor num
  processo; numa máquina com 4 núcleos, 3 ficam parados. Hoje a única saída é
  subir réplicas no orquestrador.
- **Não há como fazer IO em paralelo dentro de um request.** Um endpoint que
  busca o usuário e os pedidos dele faz as duas consultas em sequência, mesmo
  com o reactor disponível.
- **O `:health` usa uma thread por check** em cada `/health/ready`, quando
  poderia usar fibers do reactor.
- **Código síncrono passa despercebido.** Um driver bloqueante (`mysql2`) ou
  um laço pesado trava todos os requests do processo, e nada avisa no dev.

"Async por padrão" aqui quer dizer: o usuário escreve código sequencial
comum, ele é não bloqueante sem configurar nada, a produção usa todos os
núcleos, e o paralelismo dentro do request é uma chamada só.

## API pública

### 1. Processos em produção

```bash
boto deploy                  # BOTO_PROCESSES=auto: um processo por núcleo
boto deploy --processes 2
BOTO_PROCESSES=4 boto deploy
boto run --processes 2       # fora do development; com reload, sempre 1
```

- O processo principal carrega o código (eager load) e abre a porta; depois
  faz fork de N workers. Cada worker roda o `start` dos plugins (conexões de
  banco e Redis abrem depois do fork, nunca são herdadas) e atende na mesma
  porta.
- O principal só supervisiona: reinicia um worker que morrer e, no
  `SIGTERM`, repassa o sinal e espera o drain de todos (mesmo
  `--shutdown-timeout` de hoje).
- `auto` = `Etc.nprocessors`. Em container com limite de CPU (cgroup), o
  número pode vir maior que a cota: a doc recomenda fixar `BOTO_PROCESSES` no
  Kubernetes.
- Em development o padrão é 1 (monólito modular, reload ligado).

### 2. IO em paralelo no request: `concurrently`

```ruby
class Pedidos::Users::Show < Boto::Endpoint
  get "/users/:id"
  param :id, Integer
  returns UserProfileSchema

  def call(id:)
    user, orders = concurrently(
      -> { Pedidos::UserRepository.find!(id) },
      -> { Pedidos::OrderRepository.where(user_id: id, limit: 10) }
    )
    { user:, orders: }
  end
end
```

- Disponível em `Boto::Endpoint`, `Boto::Operation` e `Boto::Middleware`,
  e como `Boto.concurrently` em qualquer lugar.
- Devolve os resultados na ordem dos blocos. Espera todos; se algum levantar,
  levanta o primeiro erro (pela ordem dos blocos) depois que os outros
  terminarem.
- `timeout:` opcional, em segundos: estourado, levanta
  `Boto::Concurrency::Timeout` (vira 500, como qualquer erro não tratado; o
  usuário pode resgatar e responder outra coisa).
- Com scheduler (Falcon), cada bloco roda numa fiber. Sem scheduler (testes,
  console, Puma), roda em sequência: o teste do endpoint chamando `call` direto
  continua funcionando sem reactor.
- Dentro de `Repository.transaction`, levanta
  `Boto::Concurrency::TransactionError`: as fibers usariam outras conexões do
  pool e gravariam fora da transação.

Assinatura:

```ruby
concurrently(*callables, timeout: nil) # => Array
```

### 3. `:health` em fibers

Sem API nova. Com scheduler, os checks rodam em fibers com o mesmo prazo
compartilhado; sem scheduler, continuam em threads.

### 4. Aviso de reactor bloqueado (development)

```
[boto] pedidos: the reactor was blocked for 312 ms (GET /reports/daily).
       Synchronous code or a blocking driver holds every request of the process.
```

- Ligado só em development, com limite de 100 ms. Fora do dev, desligado.
- `boto check` avisa quando o `Gemfile.lock` tem driver bloqueante conhecido
  (`mysql2` -> `trilogy`), com a alternativa.

## Estrutura

**`boto-rb` (core, sem dependência nova):**

- `lib/boto/concurrency.rb`: `Boto::Concurrency.run(callables, timeout:)`,
  com `Fiber.schedule` e `Thread::Queue#pop(timeout:)` (Ruby 3.2+, ciente do
  scheduler); erros `Timeout` e `TransactionError`; a chave de fiber storage
  `TRANSACTION_KEY`.
- `Boto.concurrently` e o helper `concurrently` em `Endpoint`, `Operation` e
  `Middleware`.
- `plugins/health.rb`: os checks passam a usar `Boto::Concurrency` quando há
  scheduler.

**`boto-rb-data`:** `Repository.transaction` grava
`Fiber[Boto::Concurrency::TRANSACTION_KEY]` durante o bloco (fiber storage é
herdado pelas fibers filhas, então o `concurrently` enxerga).

**`boto-rb-cli`:**

- `support/process_count.rb`: lê `--processes`, `BOTO_PROCESSES` e `auto`.
- `support/worker_pool.rb`: fork, supervisão e repasse de sinais, num
  supervisor próprio (veja a alternativa descartada sobre o
  `async-container`).
- `support/reactor_monitor.rb`: o aviso de reactor bloqueado (uma fiber que
  mede o atraso entre ticks).
- `Boot`: separar o carregamento do código do `app.start`, para o `start`
  rodar em cada worker.
- `run.rb` e `deploy.rb`: opção `--processes`.
- `check.rb` + `support/blocking_gems.rb`: o aviso de driver bloqueante.

## Fase do roadmap

Fase 2 ("async por padrão").

## Performance

- **Boot:** o código carrega uma vez no principal; os workers herdam por
  copy-on-write e só rodam o `start` dos plugins.
- **Por request:** nada muda no caminho de quem não chama `concurrently`. O
  `concurrently` custa uma fiber por bloco e uma `Queue`.
- **Reactor monitor:** só no dev; uma fiber acordando a cada 50 ms.
- **Benchmark:** cenário novo de IO (endpoint com 2 consultas lentas,
  sequencial x `concurrently`) e comparação de 1 x N processos.

## Segurança

- Conexões (banco, Redis) nunca atravessam o fork: abrem no `start` de cada
  worker. Um socket compartilhado entre processos mistura respostas de
  requests diferentes.
- `concurrently` dentro de transação é erro, não aviso: o padrão evita
  gravação fora da transação.
- O principal não atende requests nem lê o corpo de nada; só supervisiona.

## Compatibilidade

- Minor (0.25.0). Mudança de comportamento: `boto deploy` passa de 1 para N
  processos. Quem depender de estado em memória entre requests (o store
  `:memory` do `:rate_limit`, por exemplo) passa a ter um estado por worker.
  O CHANGELOG avisa e sugere o store Redis ou `BOTO_PROCESSES=1`.
- `boto run` em development não muda.
- CHANGELOG: Added (`concurrently`, `--processes`/`BOTO_PROCESSES`, aviso de
  reactor bloqueado, aviso de driver bloqueante); Changed (`boto deploy` com N
  processos, `:health` em fibers).

## Testes planejados

- `Boto::Concurrency`: ordem dos resultados; primeiro erro; timeout; execução
  sequencial sem scheduler; execução concorrente com scheduler (dois `sleep`
  de 0,1 s terminam em ~0,1 s dentro de `Async`); `TransactionError`.
- `:health`: checks em fibers com scheduler, prazo compartilhado, check que
  estoura.
- `Repository.transaction` grava e limpa a chave de fiber storage.
- `ProcessCount`: `auto`, número, inválido, dev sempre 1 com reload.
- `WorkerPool` com dublê de container: N workers, `start` depois do fork,
  repasse de `SIGTERM`, reinício de worker morto.
- `ReactorMonitor` com relógio injetado.
- E2E: `boto deploy --processes 2`, dois PIDs atendendo, `SIGTERM` com drain.

## Fora de escopo

- Adaptador `Boto::Server` para Puma.
- Cliente HTTP async próprio para chamar outros serviços (fica para a v2,
  junto com o template `microservice`).
- Cancelar os outros blocos do `concurrently` quando um falha.

## Alternativas descartadas

- **Depender da gem `async` no core:** o core fala só Rack; `Fiber.schedule`
  e `Queue` do Ruby bastam.
- **Threads no `concurrently`:** custam mais e não usam o reactor que já
  existe.
- **Worker sem preload (cada um carrega o código):** mais memória e o erro de
  boot aparece N vezes.
- **Deixar a escala só para réplicas no orquestrador:** desperdiça núcleos em
  máquinas e VMs, e o Falcon já resolve isso.
- **`async-container` como supervisor** (revisto na implementação): o `stop`
  dele manda `INT` e depois `TERM`; no Ctrl-C o worker também recebe o `INT`
  do terminal, trataria como sinal repetido e cortaria o drain. O supervisor
  próprio repassa um único `TERM` e cabe em uma classe pequena.
