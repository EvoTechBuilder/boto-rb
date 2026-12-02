# 0036: monitoramento próprio do Boto (agente no `:telemetry`, monitor no gateway)

Status: **implementada**

Design aprovado do painel: [docs/design/gateway-monitor.html](../design/gateway-monitor.html).

## Problema

- O `:telemetry` (propostas 0033 e 0035) depende do SDK do OpenTelemetry e do
  `google-protobuf`. Mesmo otimizado, o SDK custa cerca de 5,5 µs por request
  (no hello, 28% das req/s), e quase todo esse custo é do SDK (spans, locks e
  hashes de atributos), não do Boto.
- Para ver qualquer dado, a solution precisa de uma ferramenta externa
  (Jaeger, Grafana, Datadog). Nada vem pronto.
- O painel `/_boto` do gateway mostra a estrutura da solution (serviços,
  rotas, health, env), mas não o que acontece nela, e só existe em
  development.

A proposta: uma solução de monitoramento só do Boto, sem OpenTelemetry e sem
protobuf. O `:telemetry` vira um agente leve, feito para o Boto, que manda os
dados para o gateway, e o painel `/_boto` ganha a aba **Monitor**, com uma
visão por serviço, em development e em produção.

## API pública

### Nos serviços: o agente

```ruby
# apps/pedidos/Gemfile
gem "boto-rb-telemetry"

# apps/pedidos/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry
  # ... os demais plugins
end
```

Opções, todas opcionais:

```ruby
plugin.use :telemetry,
           filter: %w[cpf],     # nomes a mascarar na query, além dos padrões (como hoje)
           log: true,           # a linha JSON por request no stdout (como hoje)
           sample: 0.05,        # fração dos requests que viram trace, além dos com erro e dos lentos
           slow: 0.5            # segundos: acima disso, o request sempre vira trace
```

Variáveis do projeto (processo ou `.env`):

| Variável | Para quê |
|---|---|
| `BOTO_MONITOR_URL` | endereço do gateway em produção (`http://borda:3000`) |
| `BOTO_MONITOR_TOKEN` | token do envio; o gateway recusa lotes sem ele |
| `BOTO_MONITOR_INTERVAL` | segundos entre os lotes (padrão `10`) |

- **Em development**, com um projeto gateway na solution, o agente entrega
  direto ao monitor do gateway, no mesmo processo: sem HTTP, sem token, sem
  lote. Sem gateway, o `boto run` avisa uma vez e o agente não coleta nada.
- **Em produção**, sem `BOTO_MONITOR_URL`, o agente não coleta nada (só o
  log, se ligado) e o request não paga nenhum custo de monitoramento.

O que o agente coleta:

| Dado | Como | Custo |
|---|---|---|
| Por rota e status: contagem, soma e histograma da duração | contadores pré-alocados no boot, uma série por rota | por request, só somas de inteiros |
| Requests em andamento | um contador | idem |
| Por operation: contagem, duração e resultado | idem, por classe | idem |
| Erros (o que virou 500) | agrupados por classe e local (a primeira linha do backtrace no código do projeto), com contagem, primeira e última vez, mensagem, rota, backtrace e o trace de uma ocorrência | só quando acontece |
| Traces | do request, dos plugins, das operations e de cada consulta SQL (pela `boto-rb-data`), com o SQL normalizado (valores trocados por `?`); guardados para a amostra (`sample:`), todos os com erro e todos os lentos (`slow:`); em development, todos | só nos guardados |
| Runtime | CPU do processo (tempo de CPU entre dois lotes), memória e limites de CPU e memória do container (cgroup), GC, uso do pool do banco | lido uma vez por lote |

O header `traceparent` do W3C (só o formato do header, sem biblioteca) é lido
na entrada, para o trace continuar o de quem chamou.

### No gateway: o monitor

```ruby
# apps/borda/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :auth, strategy: :basic, credentials: -> { plugin.env.fetch("PANEL_USERS") }
  plugin.use :gateway, retention: { metrics: 7, traces: 3 }   # dias
end
```

- **Development** (como hoje, mais o monitor): o gateway monta os serviços em
  `/<projeto>`, o painel é livre, e os dados ficam em memória (a última hora
  de métricas e os últimos traces e erros), sem tabela nem arquivo. Os dados
  sobrevivem ao reload de código e somem quando o processo reinicia.
- **Produção** (novo): o gateway **não roteia** o tráfego (isso continua com o
  ingress); ele só recebe os lotes e serve o painel.
  - `POST /_boto/ingest`: o lote do agente (JSON com gzip), com
    `Authorization: Bearer <BOTO_MONITOR_TOKEN>`. Sem o token configurado, o
    boot falha.
  - `GET /_boto`: o painel, atrás do `:auth` do projeto gateway. Sem `:auth`
    declarado, o boot falha em produção.
  - Armazenamento pela `boto-rb-data`: **SQLite por padrão**
    (`db/monitor.sqlite3`, num volume), **Postgres como opção** (o
    `config/database.yml` do projeto gateway, como em qualquer projeto).
  - **As tabelas do monitor vêm prontas na gem** e são aplicadas sozinhas no
    `start` do gateway, sem `boto db migrate`. Com Postgres e várias réplicas
    subindo juntas, a aplicação roda sob uma trava do banco (advisory lock),
    então só uma réplica aplica.
  - Retenção configurável (`retention:` em dias; padrão 7 para métricas e 3
    para traces e erros), com a limpeza feita pelo próprio gateway, de hora em
    hora.

O painel segue o [design aprovado](../design/gateway-monitor.html):

- a barra superior mostra só "gateway", sem o nome do projeto gateway;
- abas **Serviços** (o painel de hoje) e **Monitor**;
- **Monitor da solution:** período (15 min, 1 h, 24 h, 7 dias), a origem dos
  dados (instâncias, último lote, armazenamento, retenção, amostragem), os
  cards de requests, latência p95, erros e em andamento, e a tabela de
  serviços com health, instâncias, requests, p50/p95/p99, erros, CPU e
  memória contra o limite;
- **Monitor de um serviço**, em quatro abas: **Rotas** (gráficos de requests
  e latência e a tabela por rota), **Erros** (agrupados, com backtrace),
  **Traces** (a lista com o motivo de cada um ter sido guardado e a cascata de
  plugins, operations e SQL) e **Runtime** (CPU, memória, GC, pool e
  em andamento por container, e os gráficos de CPU e memória com o limite);
- gráficos com o uso atual no título e, ao passar o mouse, a linha do minuto e
  o tooltip com os valores;
- tudo servido pela própria gem (HTML, CSS e um JS pequeno, sem CDN nem
  biblioteca de gráficos).

Os dados do painel vêm de endpoints JSON do próprio gateway
(`GET /_boto/monitor/...`), com o mesmo `:auth`.

## Estrutura

**`boto-rb-telemetry`** (reescrita; sai a dependência do OpenTelemetry):

- `lib/boto/plugins/telemetry.rb`: o plugin, com as opções acima.
- `lib/boto/telemetry/collector.rb`: as séries pré-alocadas por rota, status
  e operation (montadas no `start`, a partir das rotas do `Boto::App`).
- `lib/boto/telemetry/histogram.rb`: o histograma de faixas fixas (as da
  convenção HTTP, 5 ms a 10 s), com soma e contagem.
- `lib/boto/telemetry/trace.rb`, `span.rb`: o trace de um request (objetos
  simples) e a regra de guardar (amostra, erro, lento).
- `lib/boto/telemetry/trace_context.rb`: leitura do `traceparent`.
- `lib/boto/telemetry/errors.rb`: o agrupamento dos erros.
- `lib/boto/telemetry/runtime.rb`: CPU, memória, cgroup, GC e pool.
- `lib/boto/telemetry/batch.rb`: o lote (o formato documentado no README) e
  a troca de séries entre lotes.
- `lib/boto/telemetry/sender.rb`: a thread que envia (Net::HTTP, gzip),
  descarta o lote se o gateway não responder e envia o último no `stop`.
- `lib/boto/telemetry/in_process.rb`: a entrega direta em development.
- `lib/boto/telemetry/sql.rb`: a normalização do SQL.
- Mantidos: `filter.rb`, `request_log.rb`, `operation_tracing.rb` (adaptado).
- Saem: `sdk.rb`, `otlp.rb`, `aggregations.rb`, `instrumentation.rb`,
  `instance.rb`, `request_span.rb`, `request_metrics.rb`.

**`boto-rb-data`**: um gancho pequeno no Sequel que avisa cada consulta
(SQL e duração) a quem estiver ouvindo; sem ouvinte, nada muda.

**`boto-rb-gateway`**:

- `lib/boto/plugins/gateway.rb`: aceita produção (sem montar os serviços) e
  a opção `retention:`; checa `:auth` e o token no boot em produção.
- `lib/boto/gateway/monitor/`: `ingest.rb` (recebe e valida o lote),
  `store.rb` (a interface), `memory_store.rb` (development), `sql_store.rb`
  (SQLite e Postgres pela `boto-rb-data`), `schema.rb` (aplica as tabelas
  com a trava), `retention.rb` (limpeza), `queries.rb` (o que o painel pede).
- `db/migrations/` dentro da gem: as tabelas `boto_monitor_*` (instâncias,
  séries por minuto, erros, traces, runtime por minuto).
- O painel: `panel.html.erb`, `assets/panel.css` e `assets/monitor.js`,
  seguindo o design; endpoints JSON em `/_boto/monitor/...`.
- Template `gateway`: `config/database.yml` com o SQLite do monitor e o
  `:auth` do painel comentado em `config/environments/production/plugins.rb`.

**`boto-rb-cli`**: o Dockerfile do projeto gateway (o mesmo do webapi), o
aviso de "sem gateway" no `boto run`, e o `boto check` avisando de `:telemetry`
sem `BOTO_MONITOR_URL` em produção.

## Fase do roadmap

Complementa a Fase 2 (telemetria) e entra antes da Fase 3. Em duas entregas:

1. **Esta proposta:** o agente (métricas por rota e operation, erros,
   runtime, traces com operations e SQL), o monitor do gateway em development
   e produção, e o painel do design.
2. **Depois (proposta própria):** spans de plugin, chamadas HTTP entre
   serviços (o `traceparent` na saída e o trace ligando serviços) e a
   detecção de N+1. Os alertas ficam para a v2, depois da 1.0.

## Performance

- **Boot:** o agente monta as séries a partir das rotas compiladas; o
  gateway aplica as tabelas (uma vez) e sobe a limpeza.
- **Por request (agente):** somas em séries pré-alocadas, sem alocar hash de
  atributos e sem lock; o trace só é montado quando o request entra na
  amostra, dá erro ou passa do `slow:` (o custo de decidir isso é uma
  comparação). Meta: o cenário `hello_telemetry` do benchmark a no máximo 10%
  do `hello` (hoje são 28%), e o benchmark do CI acompanha.
- **Envio:** numa thread por worker, a cada `BOTO_MONITOR_INTERVAL`, fora do
  request. O lote tem tamanho limitado (traces e erros por lote têm teto);
  o que passa do teto é descartado e contado.
- **Gateway:** grava as séries por minuto (uma linha por serviço, rota e
  status por minuto, não por request); os traces e erros chegam já filtrados
  pelo agente.

## Segurança

- **Nenhum dado de usuário sai do serviço:** sem corpo, sem headers, sem
  valores de env; a query vai mascarada (a mesma máscara de hoje); o SQL vai
  com os valores trocados por `?`; o backtrace leva caminhos e linhas.
- **Entrada protegida:** o `POST /_boto/ingest` exige o token, comparado com
  `Rack::Utils.secure_compare`; o lote tem tamanho máximo (recusado com 413) e
  o JSON é validado antes de gravar; o gateway responde 429/503 quando está
  sobrecarregado, e o agente descarta o lote.
- **Painel protegido em produção:** o boot falha sem `:auth` no projeto
  gateway; em development, livre como hoje.
- **O monitor não derruba os serviços:** o envio é assíncrono, com timeout
  curto, e falha em silêncio (conta os lotes perdidos e mostra no painel).
- **Rede:** a recomendação é deixar o gateway de monitoramento só na rede
  interna; o README explica.

## Compatibilidade

- **Quebra em relação à 0.26** (minor antes da 1.0: 0.27.0):
  - o `:telemetry` deixa de usar o OpenTelemetry: saem o `instrument:` e o
    `metrics:` (as métricas passam a ser sempre coletadas), as variáveis
    `OTEL_*` e a exportação OTLP; quem usar essas opções recebe um erro no
    boot dizendo o que mudou;
  - as gems `opentelemetry-*` e `google-protobuf` saem das dependências;
  - o gateway passa a subir em produção, só como monitor.
- **CHANGELOG:** Changed (o `:telemetry` próprio, com o guia de migração);
  Added (a aba Monitor, o gateway em produção, `BOTO_MONITOR_*`,
  `retention:`); Removed (`instrument:`, `metrics:`, OTLP).
- Quem precisa mandar dados a uma ferramenta externa fica sem caminho nesta
  versão; uma exportação pode ser proposta depois, se for pedida.

## Testes planejados

- **Agente:**
  - as séries por rota e status somam certo (contagem, soma, faixas),
    inclusive 404/405 numa série própria, e métodos desconhecidos;
  - operations com resultado e duração;
  - erros agrupados pela classe e pela primeira linha do projeto, com contagem;
  - a regra de guardar traces (amostra, erro, lento; todos em development);
  - spans de plugins, operations e SQL, com o SQL normalizado (strings,
    números, listas e `IN (...)`);
  - `traceparent` válido continua o trace, inválido é ignorado;
  - runtime com cgroup v2 (arquivos falsos num diretório de teste) e sem;
  - o lote: formato, teto de traces e erros, troca de séries entre lotes;
  - o envio: com gzip e token, descarte quando o gateway falha, último lote
    no `stop`, nada no caminho do request (com um servidor falso);
  - sem `BOTO_MONITOR_URL` em produção, o request passa direto;
  - as opções antigas (`instrument:`, `metrics:`) falham no boot com a
    mensagem de migração.
- **`boto-rb-data`:** o gancho avisa cada consulta e, sem ouvinte, não faz
  nada.
- **Gateway:**
  - o ingest: token, tamanho, JSON inválido, 429 quando cheio;
  - os dois stores (memória e SQL) com o mesmo conjunto de testes;
  - as tabelas aplicadas sozinhas, a trava com duas aplicações simultâneas
    (Postgres no CI quando disponível; SQLite sempre);
  - a retenção apaga o que passou do prazo;
  - as consultas do painel: soma entre instâncias, percentis a partir das
    faixas, por período;
  - boot em produção: falha sem `:auth` e sem token, e não monta serviços;
  - o painel renderiza as abas e os endpoints JSON respondem.
- **Benchmark:** `hello_telemetry` com o agente coletando (sem enviar);
  meta de no máximo 10% abaixo do `hello`.
- **E2E:** solution com gateway e dois serviços, `boto deploy` de cada um com
  `--processes 2`, o gateway em produção com SQLite e depois com Postgres,
  requests, e o painel mostrando os dois serviços, as instâncias, um erro e
  um trace com SQL.

## Alternativas descartadas

- **Manter o OpenTelemetry por baixo:** o custo por request vem do SDK, e o
  Boto já sabe no boot tudo de que um agente próprio precisa.
- **OTLP com JSON como formato do envio:** permitiria outras ferramentas, mas
  traz o modelo de dados do OpenTelemetry inteiro para algo que só o gateway
  lê; um formato próprio, pequeno e documentado, basta.
- **O gateway buscar os dados nos serviços (pull):** atrás de um load
  balancer, com vários containers e workers por fork, cada consulta cai num
  worker aleatório.
- **O gateway também rotear o tráfego em produção:** viraria ponto único de
  falha e disputaria CPU com os requests.
- **Monitor como template separado (`monitor`):** o painel já está no
  gateway, e o gateway já conhece os serviços pelas refs.
- **Só memória em produção:** os dados somem a cada deploy do gateway.
- **Migrations geradas no projeto gateway:** o usuário teria arquivos que
  não deve editar; as tabelas são da gem e mudam com ela.
- **Exportador Prometheus (`/metrics`):** exige agregação entre workers e
  containers, que é o que o gateway já faz.

## Desvios na implementação

- **Spans de plugin** ficam para a próxima proposta: precisam de um gancho no
  core em volta de cada plugin.
- **Agente das operations** é achado por um registro do nome do projeto para
  o agente, porque `Boto::Operation` não recebe o `env` do request.
- **Pool do banco:** `in_use` sai `nil` com o pool de fila temporizada do
  Sequel, que não expõe a contagem.
- **Store do gateway em produção** abre no primeiro uso, não no `start`: o
  `:database` é plugin de endpoint e inicia depois do `:gateway`. As
  checagens de boot (`:auth`, `BOTO_MONITOR_TOKEN`, `:database`) continuam no
  `attach`.
- **Sem `db/monitor.sqlite3` próprio:** o `boto add` já gera o
  `config/database.yml` de todo template HTTP; o monitor usa esse banco
  (SQLite por padrão, `DATABASE_URL` em produção).
- **CPU, GC e descartes** se somam dentro do minuto (os dois stores); a
  memória fica com o último lote.
