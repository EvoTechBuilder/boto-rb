# 0033: telemetria (`boto-rb-telemetry`)

Status: **implementada**

## Problema

Em produção, um serviço Boto não diz nada sobre o que está fazendo:

- Não há log de request: só o erro 500 vai para o `stderr`, sem método,
  rota, status nem tempo.
- Não há trace. Numa solution com vários serviços, não dá para seguir um
  request do `painel` até o `pedidos` e o banco, nem ver onde o tempo foi
  (agora que existe `concurrently`, isso pesa mais).
- O CLAUDE.md promete que a telemetria mascara senhas e tokens nos logs
  (o `filter_parameters` do Rails), mas ela não existe.

A Fase 2 fecha com isso, e o beta num serviço real (Fase 4) depende disso.

## API pública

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

Só isso já entrega:

1. **Um span por request**, no padrão OpenTelemetry HTTP:
   - nome `GET /users/:id` (a rota declarada, nunca o caminho com o id);
   - atributos `http.request.method`, `http.route`, `url.path`,
     `http.response.status_code` e `boto.project`;
   - continua o trace de quem chamou (header `traceparent`, W3C);
   - status de erro e a exceção registrada no span quando o request vira 500.
2. **Um span por operation** (`Pedidos::Orders::Create`), filho do span do
   request, com `boto.operation.result` = `success` ou `failure`.
3. **Uma linha de log por request**, em JSON, no `stdout`:
   ```json
   {"time":"2026-12-01T12:00:00.123Z","level":"info","project":"pedidos","method":"GET","route":"/users/:id","path":"/users/42","status":200,"duration_ms":12.4,"trace_id":"4bf9...","span_id":"00f0..."}
   ```
   Com o `trace_id`, o log leva ao trace no backend.
4. **Máscara:** valores de parâmetros da query string com nome sensível
   (`password`, `token`, `secret`, `authorization`, `api_key` e variações
   que contêm esses termos) saem como `[FILTERED]` no log e nos spans. O
   corpo do request e os headers nunca entram no log nem no span.

Opções, todas opcionais:

```ruby
plugin.use :telemetry,
           filter: %w[cpf card_number],   # nomes a mascarar, além dos padrões
           instrument: %i[pg net_http],   # instrumentações oficiais do OpenTelemetry
           log: true                      # false desliga a linha de log por request
```

- `instrument:` liga instrumentações da `opentelemetry-ruby-contrib`
  (`:pg` vira `OpenTelemetry::Instrumentation::PG`). A gem de cada uma
  (`opentelemetry-instrumentation-pg`) vai no Gemfile do projeto; se faltar,
  o boot falha dizendo qual adicionar. Assim o span de cada consulta ao
  banco e de cada chamada HTTP de saída aparece sem código do Boto para
  cada driver.

**Configuração pelas variáveis padrão do OpenTelemetry**, sem opção própria
no Boto: `OTEL_EXPORTER_OTLP_ENDPOINT`, `OTEL_EXPORTER_OTLP_HEADERS`,
`OTEL_SERVICE_NAME`, `OTEL_TRACES_SAMPLER` e afins. Elas vêm do ambiente ou
do `.env` do projeto, como qualquer variável do Boto.

- Sem `OTEL_EXPORTER_OTLP_ENDPOINT`, os spans não são exportados (nenhuma
  conexão é aberta), e os logs continuam. No development isso é o normal.
- `service.name`: `OTEL_SERVICE_NAME`; sem ele, o nome do projeto. No
  development, com vários projetos num processo só, vale o do primeiro
  projeto que liga o plugin (revisto na implementação: o plugin não conhece
  a solution), e o `boto.project` de cada span diz de qual projeto ele é.
- `OTEL_EXPORTER_OTLP_ENDPOINT`, `OTEL_EXPORTER_OTLP_HEADERS` e
  `OTEL_SERVICE_NAME` são lidas do env do projeto (processo e `.env`); as
  demais `OTEL_*` (sampler etc.) o SDK lê do processo.
- A linha de log sai com `flush` a cada request: num container, o stdout
  redirecionado guardaria as linhas no buffer até o fim do processo.

## Estrutura

**Gem nova `gems/boto-rb-telemetry/`** (depende de `boto-rb`,
`opentelemetry-sdk` e `opentelemetry-exporter-otlp`):

- `lib/boto/plugins/telemetry.rb`: o plugin `:telemetry`, global. No
  `start`, configura o SDK (uma vez por processo; cada worker do fork
  configura o seu, então a thread de exportação nasce depois do fork) e
  liga as instrumentações; no `stop`, faz `shutdown` do provider, que
  exporta os spans pendentes dentro do drain. No `call`, abre o span do
  request, chama o app e escreve a linha de log.
- `lib/boto/telemetry/request_log.rb`: monta a linha de log (pura, testável).
- `lib/boto/telemetry/filter.rb`: a máscara de parâmetros.
- `lib/boto/telemetry/operation_tracing.rb`: o span das operations,
  aplicado com `prepend` em `Boto::Operation.singleton_class` no `start`.

**Core (`boto-rb`), duas mudanças pequenas:**

- O `App` grava a rota casada em `env["boto.route"]` (a string já existe na
  rota compilada; uma escrita no hash por request) e, ao transformar um erro
  em 500, guarda a exceção em `env["boto.error"]`.
- Com a proposta 0034, os plugins rodam na ordem das linhas do
  `config/plugins.rb`. A recomendação (e o exemplo do README) é declarar o
  `:telemetry` logo depois do `:health`: o `/health` não gera span nem log
  (seria ruído a cada poucos segundos), e todo o resto, inclusive 404, 405 e
  o tempo dos outros plugins, fica dentro do span.

**CLI:** `boto check` passa a conhecer a gem do plugin (como as demais
gems de plugin).

## Fase do roadmap

Fase 2 (último item: OpenTelemetry). Depende da proposta 0034 (ordem dos
plugins pela declaração).

## Performance

- **Sem o plugin:** o único custo novo é a escrita de `env["boto.route"]`.
  O benchmark mede antes e depois (skill `benchmark`).
- **Com o plugin:** um span e uma linha de log por request. A exportação é
  em lote, numa thread do SDK fora do caminho do request (o
  `BatchSpanProcessor`). A linha de log é escrita direto no `stdout`; com
  muito volume, `log: false` deixa só os spans.
- **Sem exportador** (sem endpoint), os spans não são gravados
  (`sampled = false`), e o custo cai para o mínimo do SDK.
- O cenário do benchmark ganha um `hello` com `:telemetry` ligado, sem
  exportar, para acompanhar o custo do plugin.

## Segurança

- Corpo e headers do request nunca vão para o log nem para o span; só a
  rota, o caminho e a query string mascarada.
- Parâmetros sensíveis da query saem como `[FILTERED]` por padrão; `filter:`
  só acrescenta nomes, não remove os padrões.
- O `OTEL_EXPORTER_OTLP_HEADERS` (que costuma ter a chave do backend) vem do
  ambiente ou do `.env`, nunca do `config/plugins.rb`.
- O `trace_id` que vem de fora (`traceparent`) é aceito só no formato W3C,
  validado pelo SDK.

## Compatibilidade

- Minor (0.26.0): gem e plugin novos, opt-in. A mudança no core
  (`boto.route` e `boto.error`) não muda nenhum
  comportamento visível.
- CHANGELOG, em Added: gem `boto-rb-telemetry` e plugin `:telemetry`.

## Testes planejados

- `Filter`: nomes padrão, variações (`user_password`, `X-Api-Key`),
  `filter:` extra, valores não sensíveis intactos.
- `RequestLog`: JSON com os campos, rota ausente (404), duração, máscara.
- Plugin com o exportador em memória do SDK (`InMemorySpanExporter`):
  - nome e atributos do span de um endpoint, inclusive rota com parâmetro;
  - 404 sem rota; 500 com status de erro e exceção registrada;
  - `traceparent` de entrada vira o pai do span;
  - span da operation como filho, com `success`/`failure`;
  - `/health` sem span quando o `:health` vem antes;
  - `log: false` não escreve; com log, `trace_id` igual ao do span;
  - `instrument:` com gem ausente falha no boot com a mensagem;
  - sem `OTEL_EXPORTER_OTLP_ENDPOINT`, nenhum exportador configurado.
- Core: `boto.route` e `boto.error` gravados.
- E2E: um coletor OTLP local (Jaeger em Docker), `boto run` com
  `--processes 2`, um request e o trace visível no Jaeger.

## Fora de escopo

- Métricas (latência, volume, erros por rota): o SDK de métricas do
  OpenTelemetry em Ruby ainda não é estável. Muitos backends (Tempo,
  Datadog, Honeycomb) calculam essas métricas a partir dos spans. Fica para
  uma proposta própria quando o SDK estabilizar.
- Logs pelo sinal de logs do OpenTelemetry (também não estável em Ruby): a
  linha JSON com `trace_id` resolve a correlação.
- Instrumentação própria do Sequel: as instrumentações dos drivers (`pg`,
  `mysql2`, `trilogy`) já dão o span de cada consulta.
- Log de request no `boto run` em development sem o plugin.

## Alternativas descartadas

- **`opentelemetry-instrumentation-rack` no lugar do span próprio:** não
  conhece a rota do Boto, então o span sairia com o caminho cru
  (`GET /users/42`), o que explode a cardinalidade no backend.
- **Opções próprias para endpoint, headers e sampler:** duplicariam as
  variáveis `OTEL_*`, que todo backend e toda doc já usam.
- **Telemetria no core:** o core fica mínimo e sem dependência do
  OpenTelemetry; quem não usa não instala a gem.
- **Ligar o `:telemetry` por padrão no template `webapi`:** obrigaria todo
  projeto a instalar o SDK do OpenTelemetry. Fica opt-in e documentado.
- **Um `TracerProvider` por projeto no development:** as instrumentações
  oficiais usam o provider global, então os spans do banco ficariam fora do
  trace do request.
