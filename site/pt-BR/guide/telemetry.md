---
title: Telemetria e monitor
parent: Guia
lang: pt-BR
permalink: /guide/telemetry/
nav_order: 15
---

# Telemetria e monitor

Um agente de monitoramento próprio, sem OpenTelemetry: métricas por rota e por
operation (contagem, duração e status), erros agrupados, traces de alguns
requests (com os spans de plugins, operations, consultas SQL e chamadas HTTP
para outros serviços), detecção de N+1 (a mesma consulta repetida no request),
runtime (CPU, memória, GC e pool do banco) e uma linha de log JSON por request
no `stdout`, com a máscara de parâmetros sensíveis. Vem na gem
[`boto-rb-telemetry`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-telemetry):

```ruby
gem "boto-rb-telemetry"
```
{: data-file="apps/pedidos/Gemfile" }

O [exemplo clinic-api](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/clinic-api) manda as requests, as operations e as consultas N+1 ao management-ui, que o `boto run` sobe na porta 3900.

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry              # agente do monitor e log JSON
  # ... os demais plugins
end
```
{: data-file="apps/pedidos/config/plugins.rb" }

A gem depende do `boto-rb` na mesma versão. Logo depois do `:health`, o
`/health` não gera linha de log nem trace.

O agente envia os lotes ao management UI (a gem `boto-rb-management-ui`), que
guarda os dados e mostra tudo na aba Monitor do painel:

- **Development:** o agente entrega os lotes ao management UI no mesmo processo,
  sem variável de envio. O management UI roda ao lado do `boto run`, na própria
  porta (`BOTO_MANAGEMENT_PORT`, 3900 por padrão), e os dados ficam em memória, na última hora.
- **Production:** o management UI é um serviço próprio. Ele recebe os lotes em
  `/ingest` e guarda no banco (SQLite por padrão, ou Postgres), com retenção
  configurável. O serviço define `BOTO_MONITOR_URL` (o endereço do management UI)
  e `BOTO_MONITOR_TOKEN` (o token que o management UI confere). Sem
  `BOTO_MONITOR_URL`, o agente não coleta nada em production.

As variáveis do management UI, os usuários e a retenção estão em
{{ '/guide/running/' | relative_url }}.

O exemplo de log abaixo mostra a linha de um request com trace; o `trace_id`
leva ao trace no management UI:

```json
{"time":"2026-12-01T12:00:00.123Z","level":"info","project":"pedidos","method":"GET","route":"/users/:id","path":"/users/42","status":200,"duration_ms":12.4,"trace_id":"4bf92f3577b34da6a3ce929d0e0e4736","span_id":"00f067aa0ba902b7"}
```

Corpo e headers nunca entram no log nem nos traces, e os valores de parâmetros
sensíveis da query saem como `[FILTERED]`.

Os traces ligam os serviços: quando um request de `pedidos` chama `catalogo` por
HTTP (`Net::HTTP`), o header `traceparent` leva o trace adiante, e o management UI
mostra o trace de `catalogo` abaixo do span da chamada. A opção `propagate:` escolhe
para quais hosts o header vai. O N+1 aparece na aba N+1 do serviço e como selo
nas rotas.

O restante desta página detalha as opções, as variáveis `BOTO_MONITOR_*`, o
formato do lote e a migração da 0.26. O monitor e o painel estão no
[README do management UI](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-management-ui).

## Opções

- `filter:`: nomes de parâmetros a mascarar na query, além dos padrões (veja
  [Mascaramento](#mascaramento)). Padrão: `[]`.
- `log:`: `false` desliga a linha de log JSON por request. Padrão: `true`.
- `sample:`: fração dos requests que viram trace, além dos com erro e dos
  lentos. Entre `0` e `1`. Padrão: `0.05`.
- `slow:`: segundos. Requests que levam esse tempo ou mais viram trace sempre.
  Padrão: `0.5`.
- `http:`: `true` registra as chamadas HTTP de saída como spans `http` e envia o
  header `traceparent` nelas. `false` desliga os dois. Padrão: `true`.
- `propagate:`: para onde vai o header `traceparent`: `:all`, `:none` ou um
  Array de hosts, como `%w[catalogo]`. Só o host é comparado, sem a porta.
  Padrão: `:all`.
- `n_plus_one:`: quantas vezes a mesma instrução precisa se repetir num request
  para contar como N+1. Um Integer de 2 ou mais, ou `false` para desligar a
  detecção. Padrão: `5`.

```ruby
plugin.use :telemetry, filter: %w[cpf card_number], sample: 0.1, slow: 1,
                       n_plus_one: 10, propagate: %w[catalogo]
```

Uma opção desconhecida faz o boot falhar. As opções da 0.26 (`instrument:`,
`metrics:`, `span_processor:` e `metric_reader:`) também, com a mensagem de
migração (veja [Migração da 0.26](#migração-da-026)).

## Variáveis de ambiente

Lidas do ambiente e dos arquivos `.env` do projeto:

- `BOTO_MONITOR_URL`: endereço do management UI em production, como
  `http://management-ui:3000`. Sem ela, o agente não envia nada.
- `BOTO_MONITOR_TOKEN`: token para o envio. Obrigatório quando
  `BOTO_MONITOR_URL` está definida (sem ele, o boot falha). O management UI recusa
  lotes sem o mesmo token.
- `BOTO_MONITOR_INTERVAL`: segundos entre os lotes. Padrão: `10`. Não se aplica
  em development.

Para onde vão os lotes, por ambiente:

| Ambiente | Destino do lote | O que acontece sem management UI |
|---|---|---|
| development | o management UI do mesmo processo, sem HTTP, sem token, a cada 2 s | o agente continua coletando, mas nenhum lote é guardado; o `boto run` avisa |
| production com `BOTO_MONITOR_URL` | HTTP para `<url>/ingest`, com `Authorization: Bearer` e gzip | não se aplica |
| production sem `BOTO_MONITOR_URL` | nenhum | o agente não coleta; só o log, se ligado |

Em production, sem `BOTO_MONITOR_URL` e com `log: false`, o request passa direto,
sem custo de monitoramento. O `boto check` avisa quando um projeto usa
`:telemetry` e production não define a URL.

## O que é coletado

| Dado | Como |
|---|---|
| Por rota, verbo e status: contagem, soma e histograma de duração | contadores pré-alocados no boot, uma série por rota |
| Requests em andamento | um contador |
| Por operation e resultado (`success`, `failure` ou `error`): contagem, soma e histograma | uma série por classe e resultado |
| Erros que viraram `500`, e os levantados no bloco de um stream ou de um WebSocket (sem `trace_id`) | agrupados por classe e pela primeira linha do backtrace dentro do projeto, com contagem, primeira e última vez, mensagem, rota, backtrace e o `trace_id` de uma ocorrência |
| Traces | spans de request, operation e consulta SQL (veja Traces abaixo) |
| Runtime | CPU do processo, memória, limites do container, contagem de GC e uso do pool do banco (veja Runtime abaixo) |

Requests sem rota (404 e 405) vão para uma série com `route: null`. Verbos
desconhecidos vão para `_OTHER`, então nenhum cliente cria séries novas
inventando verbos.

Num projeto web, cada página tem a própria série (o verbo e a rota do `get`, com o `operationId`), e cada ação também: `POST /_boto/web/<classe>#<ação>`, com a classe sem o namespace do projeto, em snake_case (`POST /_boto/web/components/buy_button#buy`). O `refresh`, o `block` e o `mount` de cada view e componente usam o nome do tipo no lugar da ação. Os rótulos são montados no boot, a partir das classes do projeto: um nome que o navegador inventa não cria série, e um envelope inválido conta em `POST /_boto/web`. Veja [Testes, segurança e avisos]({{ '/gems/web/checks/' | relative_url }}).

As séries são somas de inteiros e floats em um array pré-alocado. Nada disso
aloca um hash por request.

## Traces

Um trace guarda o request e, dentro dele, spans de:

- **operation**: cada `Boto::Operation.call`, com o nome da classe;
- **sql**: cada consulta do `boto-rb-data`, com o SQL normalizado;
- **plugin**: cada plugin que roda dentro do request, com o tempo próprio (o
  tempo dos plugins que ele chama é descontado). Os plugins de endpoint (`:auth`,
  `:rate_limit`) sempre geram um, porque rodam dentro do request. Os globais só
  geram quando estão declarados depois do `:telemetry`: os de antes rodam antes
  de o request ter trace;
- **http**: cada chamada de saída feita com `Net::HTTP`, ou com `Async::HTTP`
  quando a gem `async-http` é carregada antes do agente iniciar. O nome é
  `GET host:port/path 200`. A query e o userinfo ficam de fora, e segmentos
  numéricos ou UUID viram `:id`.

Chamadas de saída para um host permitido por `propagate:` mandam o header
`traceparent`, com o pai no span `http`. Quando o serviço chamado também é um
serviço da solution, o trace dele fica pendurado sob esse span no management UI. O
trace dele também é guardado, com o motivo `parent`, quando o chamador amostrou
o request.

O SQL sai sem valores: literais de string e número viram `?`, `IN (...)` vira
`IN (?)`, e identificadores entre aspas ficam como estão. O SQL é cortado em 2000
caracteres.

Um request vira trace quando:

- acontece em development: motivo `all`, sempre;
- tem erro (`500`): motivo `error`;
- demora mais que `slow:`: motivo `slow`;
- o chamador mandou um `traceparent` com a flag de amostragem: motivo `parent`;
- cai no sorteio de `sample:`: motivo `sample`;
- tem N+1: motivo `n_plus_one`, a não ser que o motivo seja um dos quatro acima.
  Um N+1 substitui só `sample` ou nenhum motivo.

O agente lê o header `traceparent` (W3C) do request recebido e continua o trace
do chamador. Um `traceparent` inválido é ignorado. Um trace guarda até 200 spans;
o excesso é descartado. Um lote leva no máximo 100 traces; o excesso é contado em
`runtime.dropped`.

Um request que vira trace só por erro, lentidão ou N+1, sem ter sido sorteado
pelo `sample:`, guarda só o span do request, porque os spans filhos nunca foram
construídos.

## N+1

O agente conta as instruções de cada request pelo formato delas (o SQL
normalizado de [Traces](#traces)). Quando um mesmo formato se repete `n_plus_one:`
vezes ou mais num request, isso é um N+1. O agente agrupa os N+1 por rota e
formato e guarda, para cada grupo: quantos requests tiveram o caso, a maior
repetição vista num request e o trace do último deles.

As instruções contadas são as do `boto-rb-data`, então o projeto precisa do
`:database` para a detecção enxergar algum SQL. Um request sem SQL não paga nada:
o contador começa na primeira instrução.

Um lote leva no máximo 50 grupos de N+1; o excesso é descartado e contado em
`runtime.dropped`.

## Erros

Os erros de um lote são agrupados por classe e por local (a primeira linha do
backtrace dentro do projeto). Cada grupo guarda a contagem, a primeira e a última
vez, a mensagem (até 500 caracteres), até 30 linhas de backtrace, com caminhos
relativos ao projeto, e o `trace_id` de uma ocorrência.

Um lote leva no máximo 50 grupos de erro; o excesso é descartado e contado.

## Runtime

Lido uma vez por lote, nunca por request:

- `cpu`: segundos de CPU do processo desde o lote anterior;
- `memory` e `memory_source`: memória do processo. Com cgroup, vem de
  `memory.current` (`cgroup`); sem ele, de `/proc/self/statm` ou `ps`
  (`process`). O cgroup tem prioridade porque conta uma vez só as páginas
  copiadas no fork;
- `memory_limit` e `cpu_limit`: limites do container (`memory.max` e
  `cpu.max`), quando existem;
- `gc_count`: execuções de GC desde o lote anterior;
- `pool`: `size` e `in_use` do pool do banco. `in_use` é `nil` com o pool de
  fibers, que não expõe a contagem; sem banco registrado, `pool` é `nil`;
- `dropped`: traces, erros e grupos de N+1 que o lote descartou por causa dos
  limites.

## Envio

Com `BOTO_MONITOR_URL`, uma thread por processo envia o lote a cada
`BOTO_MONITOR_INTERVAL`, com timeout de 2 s. Ela começa no `start` do plugin,
depois do fork de cada worker, e o request nunca espera a rede.

- Um lote que falha (erro de rede, timeout ou resposta fora do 2xx, incluindo 429
  e 503) é descartado, sem nova tentativa. O próximo lote leva dados novos.
- Cada falha vira uma linha no `stderr` com o motivo, no máximo uma por minuto.
- O `stop` do processo envia o último lote, esperando até 5 s.

Uma falha de envio não chega ao management UI nesta versão: a contagem fica no processo,
mas não vai no lote nem é enviada ao management UI.

## Lote

O lote é JSON com gzip, enviado por `POST` para `<url>/ingest`. As chaves de
primeiro nível são `version`, `service` (o nome da pasta do projeto), `instance`
(o hostname do processo), `process` (o pid), `boto`, `started_at`, `from`, `to`,
`routes`, `operations`, `in_flight`, `errors`, `n_plus_ones`, `traces` e
`runtime`. As durações vêm em segundos, como floats. Os histogramas têm 15
faixas: de 5 ms a 10 s, mais uma acima de 10 s. Um span `http` leva um `id`, o id
pai enviado no header `traceparent`; o management UI usa esse id para ligar os traces
dos serviços.

`routes` e `operations` trazem só o que mudou desde o lote anterior. O formato
completo está no
[plano do monitor](https://github.com/EvoTechBuilder/boto-rb/blob/main/docs/plans/2026-11-30-boto-monitor.md).

Com o plugin `:jobs`, a chave `jobs` leva as filas, os jobs rodando, esperando e com
falha e os lotes, e o painel os mostra na aba Jobs do serviço. Com `panel_actions`
(ligado em development, desligado no resto), a resposta do ingest pode pedir ao projeto
que repita ou apague um job que falhou. Veja [Jobs]({{ '/guide/jobs/' | relative_url }}#a-aba-jobs).

## Log

Uma linha JSON por request, no `stdout` (o exemplo está no início desta página):

- `time`: UTC, com milissegundos.
- `level`: `info`, e `error` quando o status é `500` ou mais.
- `route` é `null` sem rota casada. `query` aparece só quando há query string,
  já mascarada.
- `trace_id` e `span_id` aparecem só quando o request tem trace.

## Mascaramento

Os valores dos parâmetros da query string cujo nome contém um destes termos
viram `[FILTERED]`, no log e nos traces:

`password`, `passwd`, `secret`, `token`, `authorization`, `api_key`, `apikey`,
`cookie`, `session`.

A comparação ignora maiúsculas e trata `-` como `_`, e o nome é decodificado antes
de comparar. Por isso `user_password` e `X-Api-Key` são mascarados. Os nomes de
`filter:` somam-se a esses. O nome do parâmetro continua no log; só o valor sai.

## Migração da 0.26

A 0.27 troca o OpenTelemetry pelo agente embutido no Boto. O que muda num projeto:

- `instrument:`, `metrics:`, `span_processor:` e `metric_reader:` deixaram de
  existir. Com eles, o boot falha e diz o que mudou. Remova as opções:

  ```ruby
  # 0.26
  plugin.use :telemetry, instrument: %i[pg], metrics: false, filter: %w[cpf]

  # 0.27
  plugin.use :telemetry, filter: %w[cpf]
  ```

- As métricas são sempre coletadas. `metrics: false` não existe mais.
- As variáveis `OTEL_*` não são mais lidas. Para o envio, use
  `BOTO_MONITOR_URL` e `BOTO_MONITOR_TOKEN`.
- As gems `opentelemetry-*` e `google-protobuf` saíram desta gem. Se o Gemfile de
  um projeto as declara, remova essas linhas e rode `boto bundle`.
- Não há exportação para ferramentas externas (Jaeger, Grafana, Datadog,
  Prometheus). O monitor é do próprio Boto; uma exportação pode ser proposta
  depois, se for pedida.

## Fora do escopo

- Alertas: v2 (depois da 1.0).
