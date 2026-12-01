# 0037: spans de plugin, chamadas HTTP entre serviços e detecção de N+1 no monitor

Status: aprovada

Continua a [0036](0036-boto-monitor.md). Os alertas ficam para a v2.

## Problema

O trace de um request mostra o request, as operations e o SQL. Ficam três
pontos cegos:

- **Plugins:** o tempo gasto no `:auth`, no `:rate_limit` ou num plugin de
  terceiro não aparece. Quando um request está lento, não dá para separar
  "o banco está lento" de "o auth está lento".
- **Serviços chamando serviços:** quando o `pedidos` chama o `catalogo`, o
  monitor mostra dois traces soltos. Não dá para ver que o request lento do
  `pedidos` estava esperando o `catalogo`.
- **N+1:** a mesma consulta repetida dezenas de vezes num request (um `find`
  dentro de um loop) só aparece se alguém abrir o trace e contar. O design da
  0036 já previa os selos "N+1", mas sem dados por trás.

## API pública

Nada muda para quem já usa o `:telemetry`: os três ligam sozinhos.

```ruby
# apps/pedidos/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry,
             n_plus_one: 10,          # repetições da mesma consulta num request (padrão 5; false desliga)
             http: true,              # chamadas HTTP de saída (padrão true; false desliga)
             propagate: :all          # para onde vai o traceparent (padrão :all; ou lista de hosts)
  plugin.use :cors, origins: %w[https://painel.loja.com]
  plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
end
```

```ruby
# apps/pedidos/operations/orders/create.rb: nenhum código novo para propagar o trace
class Pedidos::Orders::Create < Boto::Operation
  def call(order)
    response = Net::HTTP.get_response(URI("#{ENV.fetch("CATALOGO_URL")}/products/#{order.product_id}"))
    # o span "http GET catalogo:3000/products/:id 200" entra no trace,
    # e o traceparent vai no header: o trace do catalogo fica ligado a este
  end
end
```

O que aparece no painel:

- **Trace:** os spans `plugin` (`:cors`, `:auth`, `:rate_limit`) com o tempo
  próprio de cada um, e os spans `http` com método, host, caminho e status.
  Um span `http` para outro serviço da solution abre, logo abaixo, os spans do
  trace daquele serviço (o trace distribuído).
- **Rotas:** o selo "N+1" na rota que teve N+1 no período.
- **Aba N+1** do serviço (ao lado de Erros): uma linha por rota e consulta,
  com quantas vezes aconteceu, o máximo de repetições num request, a última
  vez e o link para um trace de exemplo.

### Assinaturas

- `plugin.use :telemetry` ganha:
  - `n_plus_one:` (Integer ≥ 2 ou `false`, padrão `5`);
  - `http:` (Boolean, padrão `true`);
  - `propagate:` (`:all`, `:none` ou Array de hosts, padrão `:all`).
- Core: um plugin pode definir `wrap_plugin(plugin, app)`. O `App` o chama ao
  montar cada cadeia, e o método devolve o callable que roda no lugar de
  `plugin.call(env, app)`. É a forma de um plugin observar os outros sem
  estado global.

## Estrutura

**`boto-rb` (core)**

- `lib/boto/plugin/stack.rb`: `build(plugins, inner, on_error:, wrapper: nil)`.
  Com `wrapper`, cada plugin entra embrulhado por ele. Sem `wrapper`, a cadeia
  fica como hoje.
- `lib/boto/http/app.rb`: acha o plugin que responde a `wrap_plugin` e o passa
  para as cadeias global e de endpoint.

**`boto-rb-telemetry`**

- `telemetry/plugin_spans.rb`: o `wrap_plugin`. Sem trace no request, chama o
  plugin direto. Com trace, mede o tempo próprio do plugin (o total menos o
  tempo do resto da cadeia) e grava o span `plugin`.
- `telemetry/http_spans.rb`: um `prepend` em `Net::HTTP#request` e, se a gem
  estiver carregada, em `Async::HTTP::Client#call`. Com trace no request,
  grava o span `http` e põe o `traceparent` na saída, com o id do span como
  pai. Sem trace, não faz nada.
- `telemetry/http_name.rb`: o nome do span, `GET host:porta/caminho`, sem a
  query. Segmentos numéricos e UUIDs viram `:id`.
- `telemetry/query_counter.rb`: conta a consulta normalizada por request. É
  criado só na primeira consulta, então request sem SQL não paga nada. Ao fim
  do request, a consulta que passou de `n_plus_one:` vira um grupo N+1 e o
  trace é guardado com o motivo `n_plus_one`.
- `telemetry/n_plus_ones.rb`: agrupa por rota e consulta, como o `Errors`.
- `span.rb`: um campo `id` opcional, só preenchido nos spans `http`.
- `trace_context.rb`: um `traceparent` de entrada com o flag `sampled`
  guarda o trace com o motivo `parent`. Assim, a cadeia inteira fica junta
  quando a origem foi amostrada.

**`boto-rb-gateway`**

- O lote continua na versão 1 e ganha campos opcionais:
  - `n_plus_ones` (lista);
  - `id` nos spans;
  - os motivos `parent` e `n_plus_one`.

  Um agente da 0.27 manda o lote sem eles e continua aceito.
- `db/migrations/…_create_boto_monitor_n_plus_ones.rb` e os dois stores.
- `monitor/queries`: N+1 por serviço, o selo nas rotas, e o trace distribuído
  (os traces de todos os serviços com o mesmo `trace_id`, ligados pelo
  `parent_id`).
- `api.rb`: `GET /services/:s/n_plus_ones.json`; `traces/:id.json` passa a
  trazer `children`.
- Painel: a aba N+1, o selo nas rotas e os spans filhos no trace. São os
  elementos que já estavam no design aprovado da 0036.

## Fase do roadmap

Complementa a Fase 2 (monitor), antes da Fase 3. Versão 0.28.0.

## Performance

- **No boot:**
  - os `prepend` no Net::HTTP e no Async::HTTP, uma vez por processo;
  - o embrulho de cada plugin na montagem das cadeias.
- **Por request, sem trace (o caso comum em produção):**
  - um teste de `Current.trace` por plugin;
  - nas consultas SQL: a normalização e um incremento num hash. O hash só
    existe se o request fez SQL.
- **Por request, com trace:**
  - duas leituras de relógio por plugin e um span;
  - um span por chamada HTTP de saída e um header a mais nela.
- **Meta:** o `hello_telemetry` continua a no máximo 10% do `hello` (hoje
  7,9%). Medimos antes e depois com a skill `benchmark`, com um cenário novo
  com dois plugins depois do `:telemetry`.

## Segurança

- **Span `http`:** leva método, host, porta, caminho com ids trocados por
  `:id` e status. Não leva query, headers, corpo nem credenciais da URL
  (`user:senha@`).
- **`traceparent`:** só carrega ids aleatórios e o flag de amostragem, nenhum
  dado do request. O padrão `:all` segue o W3C. Quem não quer o header indo
  para fora (APIs de terceiros) usa `propagate: %w[catalogo.interno]` ou
  `:none`.
- **`traceparent` de entrada com `sampled`:** só decide guardar o trace. Um
  cliente externo poderia forçar traces mandando o header em todo request. O
  `TraceBuffer` já tem limite por lote, então o custo fica preso a ele.
- **Consulta do N+1:** vai normalizada (sem valores), como os spans de SQL.

## Compatibilidade

- Minor (0.28.0), sem quebra:
  - o lote continua na versão 1 e só ganha campos;
  - o `wrap_plugin` é opcional no core;
  - as opções novas têm padrão.
- **Gateway 0.27 com agente 0.28:** o gateway ignora os campos novos; os
  traces chegam sem `n_plus_ones` e sem spans filhos, sem erro.
- **CHANGELOG:**
  - Added: spans de plugin, spans HTTP com `traceparent`, detecção de N+1 e a
    aba N+1;
  - Added: `wrap_plugin` no core;
  - Added: as opções `n_plus_one:`, `http:` e `propagate:`.

## Testes planejados

- **Core:**
  - `Stack.build` com `wrapper` embrulha cada plugin na ordem;
  - sem `wrapper`, a cadeia é a de hoje;
  - o `wrap_plugin` vale nas cadeias global e de endpoint.
- **Spans de plugin:**
  - o tempo próprio desconta a cadeia interna;
  - sem trace, chama o plugin direto e não aloca;
  - o plugin que levanta erro ganha span e repassa o erro.
- **HTTP:**
  - o span `http` com nome normalizado;
  - o `traceparent` com o id do span;
  - nada sem trace;
  - `propagate:` com lista e `:none`;
  - a URL com credenciais não vaza;
  - o Sender do próprio agente não é rastreado;
  - teste com `Net::HTTP` contra um servidor local em fiber e outro com
    `Async::HTTP`.
- **N+1:**
  - acima do limite vira grupo e guarda o trace;
  - abaixo do limite, nada;
  - consultas iguais com valores diferentes contam juntas;
  - `n_plus_one: false` não conta;
  - request sem SQL não aloca.
- **Gateway:**
  - o lote com e sem os campos novos;
  - N+1 nos dois stores e no Postgres;
  - trace distribuído com dois serviços;
  - a aba N+1 e o selo no painel.
- **E2E:** `pedidos` chamando `catalogo` com `--processes 2`, um endpoint com
  N+1, e o painel mostrando o trace ligado, os spans de plugin e o N+1.

## Alternativas descartadas

- **Cliente HTTP do Boto (`Boto::Client`) com a propagação embutida:** obriga
  a trocar o código que já usa Net::HTTP, Faraday ou HTTParty. O `prepend`
  cobre todos eles (o adaptador padrão do Faraday é o Net::HTTP).
- **Span do plugin com o tempo total (incluindo o resto da cadeia):** o
  primeiro plugin teria a duração do request inteiro, e o waterfall ficaria
  ilegível.
- **Hook global no core (`Boto::Plugin.instrument = ...`):** é estado global
  mutável; a rule de código limpo proíbe.
- **Detectar N+1 só nos requests amostrados:** em produção, com 1% de
  amostra, quase todo N+1 passaria despercebido.
- **Detectar N+1 no gateway, olhando os traces:** o gateway só vê os traces
  guardados, e chegaria tarde demais para guardar o trace de exemplo.
- **Propagar só para serviços da solution:** o agente não sabe os hosts dos
  outros serviços em produção (ingress, DNS interno); fica como opção em
  `propagate:`.
