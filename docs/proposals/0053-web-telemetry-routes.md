# 0053: rotas do template web no `:telemetry` e no painel

## Problema

Um projeto web (proposta 0050) aceita o `plugin.use :telemetry`, mas o monitor
não separa as páginas nem as ações:

- O agente cria as séries a partir de `app.endpoints`
  (`boto-rb-telemetry/lib/boto/plugins/telemetry.rb:33`). As páginas entram
  pelo `Builder#endpoint` (`register_extra`), que de propósito fica fora de
  `App#endpoints`, e as rotas do runtime (`POST /_boto/web`, assets) são
  rotas cruas (`Builder#raw`). No coletor, uma rota que não está na lista
  vira `nil` (`metrics/collector.rb:36`): todas as páginas e todas as ações
  caem numa série só, sem nome.
- Uma ação chega como `POST /_boto/web` e roda pela entrada da página
  (`Transports::Http` chama `builder.run` com a entrada do `GET`), então o
  `boto.route` dela é a rota da página com o verbo `POST`. Mesmo com a
  página registrada, as ações de todos os componentes da página ficariam
  juntas, sem o nome da ação.
- A aba Serviços do management-ui lista as rotas por `app.endpoints`
  (`panel/service_info.rb:35`): um projeto web aparece sem as páginas.

Os erros e os traces já levam o `boto.route` do request, então mostram o
caminho; só as séries (contagem, latência, status) e o painel perdem.

## API pública

Nada muda no código do usuário. Basta ligar o plugin, como num webapi:

```ruby
# apps/storefront/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry
  plugin.use :hosts, allow: plugin.env.fetch("ALLOWED_HOSTS", "").split(",").reject(&:empty?)
  plugin.use :secure_headers
  plugin.use :sessions
  plugin.use :csrf
end
```

```ruby
# apps/storefront/Gemfile
gem "boto-rb-telemetry"
```

O monitor passa a ter uma linha por página e uma por ação:

```text
GET   /products                              ProductsIndex   p95 12 ms
POST  /_boto/web/products/index#refresh                      p95  8 ms
POST  /_boto/web/components/buy_button#buy                   p95 31 ms
POST  /_boto/web/components/buy_button#mount                 p95  4 ms
POST  /_boto/web                                             (envelope ou snapshot inválido)
GET   /_boto/web/events                                      (stream; já medido pelo :stream_observer)
```

- **Página:** o verbo e a rota do `get` da página, com o `operationId` do
  OpenAPI (`Boto::OpenAPI.operation_id`, o mesmo nome que o spa usa).
- **Ação:** `POST /_boto/web/<classe>#<nome>`, com a classe sem o namespace
  do projeto, em snake_case (`Storefront::Components::BuyButton` ->
  `components/buy_button`). Os outros tipos do protocolo usam o nome do tipo:
  `#refresh`, `#block` e `#mount`.
- **`POST /_boto/web` sozinho:** o request que falha antes de achar a classe
  (envelope malformado, snapshot adulterado ou vencido) fica na linha da rota
  crua.
- **Assets** (`/boto-web/...`): cada rota crua vira uma linha, com o padrão da
  rota (`/boto-web/:file`), nunca o caminho pedido.

A aba Serviços passa a listar as páginas, com o tipo `page` ao lado do
nome da classe; as ações e as rotas cruas não entram nela (não são rotas que
alguém abre).

### Core (`boto-rb`)

```ruby
app.route_labels
# => [
#   #<Boto::App::RouteLabel verb="GET",  route="/products", operation="ProductsIndex", kind: :page>,
#   #<Boto::App::RouteLabel verb="POST", route="/_boto/web/components/buy_button#buy", operation=nil, kind: :action>,
#   ...
# ]
```

- `Boto::App::RouteLabel = Data.define(:verb, :route, :operation, :kind)`,
  com `kind` em `:endpoint`, `:page`, `:action` e `:raw`.
- `App#route_labels`: as dos endpoints (com o `operation_id`), as que as
  extensões declararam e as das rotas cruas. Montada no boot, congelada.
- `Builder#endpoint(klass, kind: :page)`: além de registrar, guarda o rótulo
  da rota com o `operation_id`.
- `Builder#raw`: guarda o rótulo `kind: :raw` da rota crua.
- `Builder#label(verb, route, kind:)`: rótulo de uma rota que não está no
  roteador (as ações), para quem mede.

### `boto-rb-web`

- Hoje o `builder.run` da ação troca o `env["boto.route"]` pela rota da
  página. No `POST`, o `PageRoute` volta o valor para `/_boto/web` antes de
  chamar o `Dispatcher`.
- O `Dispatcher` escreve o rótulo da classe e da ação (ou do tipo) depois de
  conferir o snapshot e de achar a ação na `definition`. O rótulo vem de uma
  tabela montada no boot; nenhum nome vindo do navegador vira string nova.

### `boto-rb-telemetry` e `boto-rb-management-ui`

- O `:telemetry` monta as séries a partir de `app.route_labels`, no lugar de
  `app.endpoints`.
- O `ServiceInfo.routes_of` lista os rótulos `:endpoint` e `:page`.

## Estrutura

- `gems/boto-rb/lib/boto/http/app/route_label.rb`: o `Data`.
- `gems/boto-rb/lib/boto/http/app/builder.rb`: `endpoint(kind:)`, `raw` e
  `label` guardam os rótulos.
- `gems/boto-rb/lib/boto/http/app.rb`: `route_labels`.
- `gems/boto-rb-web/lib/boto/web/route_labels.rb`: a tabela classe ->
  ação/tipo -> rótulo, montada do `Registry` (os `definition.actions` de cada
  view e componente).
- `gems/boto-rb-web/lib/boto/web/app_extension.rb`: declara os rótulos das
  ações no builder.
- `gems/boto-rb-web/lib/boto/web/page_route.rb`: no `POST`, volta o
  `boto.route` para a rota crua.
- `gems/boto-rb-web/lib/boto/web/dispatcher.rb`: escreve o rótulo no env.
- `gems/boto-rb-telemetry/lib/boto/plugins/telemetry.rb`: `attach` lê
  `app.route_labels`.
- `gems/boto-rb-management-ui/lib/boto/management_ui/panel/service_info.rb`:
  `routes_of` lê `app.route_labels`.

## Fase do roadmap

Fase 4 (em andamento): fecha uma lacuna do template web antes do beta num
serviço real.

## Performance

- **Boot:** uma passada pelo `Registry` para montar a tabela de rótulos
  (strings congeladas, uma por ação mais três por classe) e uma pelos
  rótulos para as séries do agente, que já são pré-alocadas.
- **Por request:** numa ação, uma busca em hash (classe, depois ação) e uma
  escrita no env, sem alocar. Num `GET` de página, nada muda: o
  `boto.route` já é a rota da página. Sem o `:telemetry`, o custo é o mesmo
  (a escrita no env). O benchmark `web_action` mede antes e depois (rule
  `performance.md`).
- **Séries:** limitadas no boot pelo número de páginas, componentes e ações;
  um nome de ação desconhecido continua 400 (`unknown_action`) e cai na
  linha `POST /_boto/web`, nunca cria série.

## Segurança

- O rótulo é escolhido de uma tabela montada no boot: o navegador não
  consegue criar uma série nem injetar texto no monitor mandando um nome de
  ação ou de classe inventado.
- O rótulo só é escrito depois de o snapshot ser conferido; um request com
  snapshot inválido fica na linha da rota crua.
- Nada do envelope (args, `changed`, states) entra no rótulo, no log nem no
  trace. O mascaramento do `:telemetry` (query) segue como está.

## Compatibilidade

Minor, sem breaking change.

- `App#endpoints` continua igual (só endpoints, base do OpenAPI).
- Quem já usa `:telemetry` num webapi vê as mesmas séries.
- Um projeto web com `:telemetry` passa a ter séries por página e por ação
  no lugar da série sem rota.

CHANGELOG, `Added`:

- `App#route_labels` e `Builder#label` (`boto-rb`).
- Séries por página e por ação no `:telemetry` de um projeto web, e as
  páginas na aba Serviços do management-ui.

## Testes planejados

- `boto-rb`: `route_labels` traz endpoints, extras (`kind: :page`, com
  `operation_id`), rótulos declarados e rotas cruas; congelado.
- `boto-rb-web`:
  - `RouteLabels` a partir de um registry com página e componente: um rótulo
    por ação mais `refresh`, `block` e `mount`;
  - o `Dispatcher` escreve o rótulo da ação no env, o do `mount` do filho,
    e nada quando o snapshot é inválido ou a ação não existe;
  - pela pilha Rack (`Rack::MockRequest`): um `GET` de página e um `POST` de
    ação chegam ao agente com o rótulo certo.
- `boto-rb-telemetry`: o coletor recebe as séries de `route_labels`; um
  request de página e um de ação contam na própria série, não na `nil`.
- `boto-rb-management-ui`: `ServiceInfo` lista a página com `kind: :page` e
  não lista ações nem rotas cruas.
- Benchmark `web_action` e `web_page` antes e depois.

## Fora de escopo

- **Telemetria do navegador no runtime `boto-web`** (Web Vitals, erros de JS,
  como o `browser:` do spa). O spa usa a lib `web-vitals` e o receptor confere
  as operações do `public/.boto/operations.json`; no web, isso seria um agente
  próprio no runtime (com o orçamento de 15 KB em gzip) e um receptor que lê
  os rótulos de página. Vale uma proposta própria, depois desta.
- Selos `page` e `action` nas linhas do monitor.
- Ligar o `:telemetry` por padrão no `boto add web`: o webapi também não liga,
  e o plugin exige a gem no Gemfile do projeto.

## Alternativas descartadas

- **Pôr as páginas em `App#endpoints`:** entrariam no OpenAPI e no cliente
  TypeScript do spa, que não sabem o que é uma página.
- **Rótulo por página + componente + ação:** o mesmo componente em várias
  páginas multiplicaria as séries; a página de cada ação já aparece no trace.
- **Rótulo com o nome que o navegador mandou:** série ilimitada e texto do
  cliente no monitor.
- **Uma rota no roteador por ação (`POST /_boto/web/:classe/:acao`):** muda o
  protocolo e o runtime JS por uma questão de métrica.
