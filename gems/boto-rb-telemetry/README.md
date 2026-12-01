# boto-rb-telemetry

Telemetria para projetos Boto: um span OpenTelemetry por request e um por
operation, uma linha de log JSON por request no `stdout` e a máscara de
parâmetros sensíveis. Tudo entra pelo plugin `:telemetry`; sem ele, nada muda.

## Instalação

Adicione a gem ao Gemfile do projeto e rode `boto bundle`:

```ruby
# apps/pedidos/Gemfile
gem "boto-rb-telemetry"
```

Cada instrumentação de `instrument:` (veja abaixo) precisa da própria gem
`opentelemetry-instrumentation-<nome>` no Gemfile do projeto.

A gem depende da `boto-rb` na mesma versão.

## Plugin

Ative o plugin no `config/plugins.rb` do projeto:

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry
  # ... os demais plugins
end
```

Recomendado logo depois do `:health`: o `/health` não gera span nem linha de
log, e o resto da execução fica dentro do span do request. Os plugins rodam na
ordem das linhas.

## Opções

- `filter:`: nomes de parâmetros a mascarar, além dos padrões (veja
  [Máscara](#máscara)). Padrão: `[]`.
- `instrument:`: instrumentações oficiais do OpenTelemetry a ligar. Padrão: `[]`.
- `log:`: `false` desliga a linha de log por request. Padrão: `true`.

```ruby
plugin.use :telemetry,
           filter: %w[cpf card_number],
           instrument: %i[pg net_http],
           log: true
```

### Instrumentações

`instrument:` aceita `:pg`, `:mysql2`, `:trilogy`, `:net_http`, `:redis` e
`:faraday`. Cada uma liga a instrumentação correspondente da
`opentelemetry-ruby-contrib` (por exemplo, `:pg` liga
`OpenTelemetry::Instrumentation::PG`), e o span de cada consulta ou chamada
HTTP de saída passa a aparecer no trace sem código do Boto.

Se a gem da instrumentação não estiver no Gemfile do projeto, o boot falha
dizendo qual gem adicionar. Um símbolo fora da lista também falha no boot.

## Variáveis de ambiente

Lidas do ambiente e dos `.env` do projeto, como as demais variáveis do Boto:

- `OTEL_EXPORTER_OTLP_ENDPOINT`: endpoint OTLP/HTTP para onde os spans vão. O
  caminho `/v1/traces` é acrescentado, a não ser que o endpoint já o tenha.
  **Sem ela, nada é exportado e nenhuma conexão é aberta.** Os logs continuam,
  sem `trace_id` e `span_id`. No development isso é o normal.
- `OTEL_EXPORTER_OTLP_HEADERS`: cabeçalhos do exportador, no formato
  `chave=valor,chave2=valor2` (por exemplo, a autenticação do backend).
- `OTEL_SERVICE_NAME`: nome do serviço no trace. Sem ele, vale o nome da pasta
  do projeto.

As demais variáveis `OTEL_*` (como `OTEL_TRACES_SAMPLER`) são lidas pelo SDK do
processo, sem opção própria no Boto.

No development, com vários projetos no mesmo processo, cada span leva o
atributo `boto.project` com o nome do projeto ao qual ele pertence.

## Span do request

Um span do tipo `SERVER` por request:

- **Nome**: método e rota casada, como `GET /users/:id`. A rota é a declarada no
  endpoint, nunca o caminho com o id. Sem rota casada (um `404`, por exemplo), o
  nome é só o método.
- **Atributos**: `http.request.method`, `url.path`, `url.query` (só se houver
  query string, já mascarada), `http.route` (só com rota casada),
  `http.response.status_code` e `boto.project`.
- **Contexto**: continua o trace de quem chamou, lendo o header `traceparent`
  (W3C).
- **Erro**: quando o request vira `500`, o span recebe o status de erro e a
  exceção é registrada como evento. O status carrega a classe da exceção, não
  a mensagem.

## Span das operations

Cada `Boto::Operation.call` vira um span interno, filho do span do request:

- **Nome**: o nome da classe, como `Pedidos::Orders::Create`.
- **`boto.operation.result`**: `success` ou `failure`.
- **`boto.operation.failure`**: só em falha, com o código do erro da operation.

## Linha de log

Uma linha JSON por request, no `stdout`:

```json
{"time":"2026-12-01T12:00:00.123Z","level":"info","project":"pedidos","method":"GET","route":"/users/:id","path":"/users/42","status":200,"duration_ms":12.4,"trace_id":"4bf92f3577b34da6a3ce929d0e0e4736","span_id":"00f067aa0ba902b7"}
```

- `time`: UTC, com milissegundos.
- `level`: `info`, e `error` quando o status é `500` ou mais.
- `project`, `method`, `route` (`null` sem rota casada), `path`, `status` e
  `duration_ms`.
- `query`: só se houver query string, já mascarada.
- `trace_id` e `span_id`: só quando há span gravando (com o SDK configurado).
  Com eles, a linha leva ao trace no backend.

O corpo do request e os headers nunca entram no log nem no span.

## Máscara

Parâmetros da query string cujo nome contém um destes termos têm o valor trocado
por `[FILTERED]`, no log e nos spans:

`password`, `passwd`, `secret`, `token`, `authorization`, `api_key`, `apikey`,
`cookie`, `session`.

A comparação ignora maiúsculas e trata `-` como `_`, e o nome também é decodificado
antes de comparar. Assim `user_password` e `X-Api-Key` são mascarados. Os nomes
extras de `filter:` se somam a esses. O nome do parâmetro continua no log; só o
valor sai.

## Processos

Com `boto run --processes N` ou `boto deploy` fora de development, cada worker
configura o SDK depois do fork, com o próprio pid. Ao parar, o `stop` (a
drenagem do worker) exporta os spans que ainda estão na fila.

## Fora de escopo

- **Métricas**: não são geradas pela gem.
- **Sinal de logs do OpenTelemetry**: ainda não é estável em Ruby. A linha de
  log do Boto é JSON no `stdout`, e muitos backends calculam métricas a partir
  dos spans.
- **Instrumentação própria do Sequel**: as instrumentações oficiais de
  `instrument:` são a forma de cobrir os drivers.
