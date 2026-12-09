# 0058: `Boto::View` volta para `views/` e só renderiza o retorno do endpoint

Status: aprovada

## Problema

A proposta 0051 juntou página e endpoint no `Boto::PageEndpoint`: a mesma
classe declara a rota, busca os dados no `mount` e guarda o state da tela.
Com isso, a página chama repository e operation direto:

```ruby
class Storefront::Products::Index < Boto::PageEndpoint
  get "/products"
  state :products, [Sales::ProductSchema], default: [], readonly: true

  def mount
    self.products = Sales::ProductRepository.all(order: :id).map(&:to_h)
  end
end
```

A camada de visualização passa a conhecer a de negócio, ao contrário do
resto do Boto, onde o caminho é sempre `endpoint -> operation <->
repository <-> banco`. A página também não tem contrato: o que ela mostra
não sai no OpenAPI e não pode ser testado como um endpoint.

O ciclo passa a ser:

```mermaid
flowchart LR
  subgraph visualizacao["Visualização (boto-rb-web)"]
    view["Boto::View<br/>(views/)"]
    component["Boto::Component<br/>(components/)"]
  end
  subgraph servidor["Servidor"]
    endpoint["Boto::Endpoint<br/>(endpoints/)"]
    operation["Boto::Operation<br/>(operations/)"]
    repository["Boto::Repository<br/>(repositories/)"]
    pubsub[(":pubsub")]
  end
  db[("Banco")]

  view -- "GET da página e call_endpoint" --> endpoint
  endpoint -- "retorno do returns: mount" --> view
  component -- "source e call_endpoint" --> endpoint
  endpoint -- "retorno" --> component
  endpoint --> operation
  endpoint -. "só leitura" .-> repository
  operation <--> repository
  repository <--> db
  operation -- "publish" --> pubsub
  pubsub -. "aviso: a view roda o endpoint de novo" .-> view
```

- **A view só vê o retorno do endpoint dela.** Quem busca e altera dados é
  sempre um `Boto::Endpoint`; a view nunca passa dele.
- **O endpoint pode ler direto do repository.** Um GET que só lista não
  precisa de operation; regra de negócio e escrita passam sempre por uma.
  Essa parte não é conferida: a regra rígida é a da fronteira da view.
- **Uma página, um endpoint.** Uma página com dados de várias fontes não
  junta endpoints: o endpoint dela chama as operations em paralelo
  (`concurrently`) e devolve tudo junto, num request só. `call_endpoint`
  dentro do `mount` é recusado.
- **Dados de todas as páginas** (o usuário no layout, o contador de
  notificações) vêm de um componente com o próprio endpoint
  (`source Painel::Me::Show`), e não repetidos no retorno de cada página.
- **Tempo real:** o `publish` de uma operation só avisa a view; o dado não
  vai junto. Ao receber o aviso, a view roda de novo o endpoint dela (e o
  componente, o do `source`), com o `:auth` e o `authorize`. O dado da tela
  continua vindo sempre do endpoint.

## API pública

### O endpoint é um endpoint comum

```ruby
# apps/storefront/src/endpoints/products/index.rb
class Storefront::Products::Index < Boto::Endpoint
  get "/products"
  returns [Sales::ProductSchema]

  def call = Sales::Products::List.call.value!
end
```

### A view fica em `views/`, ao lado do template

```
apps/storefront/src/views/products/
├── index.rb            # Storefront::Views::Products::Index < Boto::View
├── index.html.erb
└── index.css
```

```ruby
# apps/storefront/src/views/products/index.rb
class Storefront::Views::Products::Index < Boto::View
  state :products, [Sales::ProductSchema], readonly: true
  state :query, String, default: ""

  computed def visible = products.select { _1[:name].include?(query) }

  # Recebe o retorno do Storefront::Products::Index#call, já serializado pelo returns.
  def mount(products)
    self.products = products
  end

  arg :id, Integer
  action def buy(id:)
    call_endpoint Storefront::Cart::Add, product_id: id   # roda o endpoint, com auth e authorize
    reload                                                 # roda o endpoint da página de novo e chama o mount
  end
end
```

- **Ligação:** a view espelha o endpoint pelo caminho:
  `endpoints/products/index.rb` -> `views/products/index.rb` e
  `views/products/index.html.erb`. Um endpoint com view responde HTML a um
  navegador (`Accept: text/html`) e JSON ao resto, com o mesmo `call`; o
  OpenAPI descreve os dois. Uma view sem endpoint, ou o contrário quando o
  template existe, para o boot com a mensagem do arquivo que falta.
- **`mount(retorno)`:** recebe o que o `call` devolveu, depois do
  `returns` (um Hash ou Array de Hashes, nunca o objeto do model). Um
  `not_found`, `unauthorized` ou erro do endpoint vira a página de erro,
  sem chegar à view.
- **Ações:** `action def` só muda o state ou chama endpoints:
  - `call_endpoint(Classe, **params)` roda o endpoint no mesmo processo,
    com os plugins de endpoint (`:auth`, `authorize`, `rate_limit`) e o
    principal do request, e devolve o retorno serializado. Um erro do
    endpoint (422, 403) chega à ação como `Boto::View::EndpointError`, com
    o status e os erros, para a view mostrar.
  - `reload` roda de novo o endpoint da página e chama o `mount`.
- **Sem request:** a view não tem `env`, `request`, `principal` nem
  cookies. O que ela precisa mostrar (o nome do usuário, por exemplo) vem
  no retorno do endpoint. Cookies ficam no endpoint (proposta 0057).
- **Componentes:** seguem em `src/components/` com template em
  `views/_components/`, com a mesma regra: recebem dados por `input` e
  chamam endpoints nas ações. Um componente pode ter o próprio endpoint,
  para dados que se repetem em toda página (o layout):

  ```ruby
  class Painel::Components::CurrentUser < Boto::Component
    source Painel::Me::Show          # um GET sem params; roda com o principal do request
    state :me, MeSchema, readonly: true

    def mount(me) = self.me = me
  end
  ```
- **Tempo real:** `subscribe { "canal" }` continua na view e no
  componente, como hoje: o evento só avisa. A diferença é o que roda ao
  receber: em vez do `mount` com acesso ao negócio, o `reload` (o endpoint
  da página, ou o `source` do componente, e depois o `mount` com o
  retorno).
- **Gerador:** `boto g view <feature>/<action> [get <rota>]` gera o
  endpoint (se faltar), a view, o template e os testes dos dois.

### Componentes, em exemplos

Os exemplos são do console do `helpdesk` (proposta 0056). Um componente
tem um de quatro papéis, e a regra é a mesma em todos: dado do servidor só
chega por um endpoint.

```mermaid
flowchart LR
  page["Página<br/>Views::Tickets::Show"]
  badge["StatusBadge<br/>só input"]
  composer["ReplyComposer<br/>state local, call_endpoint"]
  user["CurrentUser<br/>source"]
  history["TicketHistory<br/>source com input, subscribe"]
  show["Tickets::Show"]
  create["Messages::Create"]
  me["Me::Show"]
  events["Tickets::Events::Index"]

  page -- "input" --> badge
  page -- "input" --> composer
  composer -- "emit :sent" --> page
  composer -- "call_endpoint" --> create
  page -- "input" --> history
  show -- "mount" --> page
  me -- "mount" --> user
  events -- "mount" --> history
```

#### 1. Só apresentação: recebe `input` e desenha

Não tem endpoint nem ação. É o caso mais comum: um pedaço de tela repetido.

```ruby
# src/components/status_badge.rb
class Console::Components::StatusBadge < Boto::Component
  selector "boto-status-badge"
  input :status, String

  computed def label = { "open" => "Aberto", "pending" => "Aguardando", "closed" => "Fechado" }.fetch(status)
end
```

```erb
<%# src/views/_components/status_badge.html.erb %>
<span class="badge badge-<%= status %>"><%= label %></span>
```

```erb
<%# na página: o pai passa o dado que recebeu do endpoint dele %>
<boto-status-badge [status]="ticket.status"></boto-status-badge>
```

#### 2. Estado local e uma ação que grava: `call_endpoint` e `emit`

O texto que o atendente digita é estado do componente (não vai a lugar
nenhum até o envio). Enviar chama o endpoint que cria a mensagem, com o
`:auth`, o `authorize` e o schema dele. Um 422 do endpoint volta como
`EndpointError`, e o componente mostra os erros sem sair da tela. No
sucesso, avisa o pai com `emit`.

```ruby
# src/components/reply_composer.rb
class Console::Components::ReplyComposer < Boto::Component
  selector "boto-reply-composer"
  input :ticket_id, Integer
  state :body, String, default: ""
  state :errors, [String], default: []

  action def send_reply
    message = call_endpoint Tickets::Messages::Create, ticket_id:, body:
    self.body = ""
    self.errors = []
    emit :sent, message_id: message[:id]
  rescue Boto::View::EndpointError => error
    self.errors = error.messages         # o 422 do schema, já em texto
  end
end
```

```erb
<%# src/views/_components/reply_composer.html.erb %>
<form (submit)="send_reply">
  <textarea [(model)]="body"></textarea>
  <% errors.each do |message| %><p class="error"><%= message %></p><% end %>
  <button [disabled]="pending?(:send_reply)">Responder</button>
</form>
```

```erb
<%# na página do chamado: o pai roda o endpoint dele de novo quando a resposta sai %>
<boto-reply-composer [ticket_id]="ticket.id" (sent)="reload"></boto-reply-composer>
```

O componente não sabe que existe um repository de mensagens nem uma
operation de SLA: ele só conhece o endpoint `Tickets::Messages::Create`,
o mesmo que o spa e o Swagger UI usam.

#### 3. Dados próprios, iguais em toda página: `source`

O nome do atendente e o contador de chamados dele aparecem no layout de
todas as páginas. Em vez de cada endpoint devolver isso, o componente tem o
próprio endpoint.

```ruby
# src/components/current_user.rb
class Console::Components::CurrentUser < Boto::Component
  selector "boto-current-user"
  source Tickets::Me::Show               # GET /me, com o principal do request
  state :me, Tickets::MeSchema, readonly: true

  def mount(me) = self.me = me
end
```

```erb
<%# src/views/_layouts/application.html.erb %>
<header><boto-current-user></boto-current-user></header>
<main><%= yield %></main>
```

Ao montar a página, o servidor roda o `Tickets::Show` da página e o
`Tickets::Me::Show` do componente em paralelo (`concurrently`), cada um com
o `:auth` e o `authorize` dele.

#### 4. Dados próprios que dependem de um input, ao vivo: `source` com params e `subscribe`

O histórico do chamado é grande, então vem do próprio endpoint, paginado,
e não do endpoint da página. Os params do `source` saem dos inputs. Quando
uma operation publica no canal do chamado, o componente roda o endpoint de
novo.

```ruby
# src/components/ticket_history.rb
class Console::Components::TicketHistory < Boto::Component
  selector "boto-ticket-history"
  input :ticket_id, Integer
  source Tickets::Events::Index, ticket_id: :ticket_id   # param do endpoint <- input
  state :events, [Tickets::EventSchema], readonly: true

  subscribe { "tickets:#{ticket_id}" }    # só um aviso: o dado vem do endpoint

  def mount(events) = self.events = events
end
```

```ruby
# src/operations/messages/create.rb (no servidor, não na view)
publish("tickets:#{ticket.id}", :changed, nil)
```

#### O que o `source` (e o `call_endpoint`) aceita

Conferido no boot, com o nome da classe e do endpoint na mensagem:

1. **Só endpoints do mesmo projeto.** Um endpoint roda com os plugins, o
   `:auth` e a configuração do projeto dele, e o app de um projeto não monta
   a pilha de outro. Para mostrar dados de uma ref, o endpoint do próprio
   projeto chama a operation da ref:

   ```ruby
   # apps/storefront/src/endpoints/products/index.rb (storefront refs sales)
   class Storefront::Products::Index < Boto::Endpoint
     get "/products"
     returns [Sales::ProductSchema]

     def call = Sales::Products::List.call.value!
   end
   ```
   Vale também para o `call_endpoint`.
2. **Só leitura: `get` ou `query`.** O `source` roda na montagem e a cada
   aviso do `subscribe`, sem o usuário pedir; um `post` gravaria a cada
   recarga. Alterar dados é papel do `call_endpoint`, numa ação, que aceita
   qualquer verbo.
3. **Com `returns`.** O `mount` recebe o retorno serializado pelo schema;
   sem contrato, o boot recusa.
4. **Todos os params obrigatórios mapeados.** Em `source
   Tickets::Events::Index, ticket_id: :ticket_id`, cada param obrigatório
   do endpoint vem de um `input` do componente (ou de um valor fixo). Param
   faltando, ou input que não existe, para o boot com os dois nomes.
5. **Nada de stream.** Um endpoint com `events` (SSE) não serve de
   `source`; o tempo real da view é o `subscribe`, que roda o `source` de
   novo.

**Pode:** qualquer endpoint do projeto que cumpra o resto, inclusive um da
API pública (o `Tickets::Me::Show` atende o `CurrentUser` do console e o
spa). Ele roda com os plugins de endpoint (`:auth`, `authorize`,
`rate_limit`) e o principal do request. Um 403 ou 404 do `source` vira a
página de erro na montagem; num aviso do `subscribe`, o componente mantém o
último estado e o erro vai para o log.

#### O que cada peça pode usar

| Peça | Página (`Boto::View`) | Componente |
|---|---|---|
| `input` | não | sim |
| `state`, `computed def`, `action def`, `arg` | sim | sim |
| `mount(retorno)` | sim, com o endpoint espelhado | sim, com o `source` (se tiver) |
| `source Endpoint, param: :input` | não (o endpoint é o espelhado) | sim |
| `call_endpoint`, `reload` | sim | sim |
| `emit` | não | sim |
| `subscribe` | sim | sim |
| operation, repository, model, `env`, cookies | não | não |

### A regra é conferida

- **`boto check` falha** com uma view ou um componente que referencia uma
  operation, um repository, um model ou uma constante das pastas deles
  (análise do Prism, com arquivo e linha).
- **Em development e test,** chamar uma operation ou um repository durante
  o `mount`, uma ação ou o render levanta `Boto::View::LayerError`, com o
  caminho certo (`call_endpoint`). Em produção a checagem não roda.

## Estrutura

- `boto-rb-web`: `Boto::View` (a `Boto::Component` com `mount(retorno)`,
  `call_endpoint` e `reload`) no lugar do `Boto::PageEndpoint`;
  `Boto::Web::ViewLoader` volta a carregar `views/**/*.rb` sob
  `<Projeto>::Views`; a negociação HTML/JSON no `PageRoute`; o
  `Dispatcher` roda as ações com o endpoint da página; o
  `Boto::ViewsLayoutError` (um `.rb` em `views/`) sai.
- `boto-rb` (core): o endpoint ganha a resposta HTML quando uma extensão
  registra uma view para ele (gancho no `Boto::AppExtensions`), e
  `Boto::Endpoint.invoke(env, **params)` para o `call_endpoint`.
- `boto-rb-cli`: geradores `view` e `component`; avisos do `boto check`
  (a regra acima, e os que hoje olham para `PageEndpoint`).
- Site (guia de views, referência, capítulo 9 do tutorial) e o
  `storefront` do tutorial, nas duas línguas.

## Fase do roadmap

2.0.0, com a 0057, antes dos exemplos (0056).

## Performance

- **Boot:** a ligação endpoint -> view é resolvida uma vez, como as rotas.
- **Request:** o GET de uma página roda o endpoint e depois o render, sem
  serializar para JSON e ler de volta: o `mount` recebe o Hash que o
  `returns` montou. O `call_endpoint` de uma ação reaproveita a cadeia de
  plugins montada no boot. A checagem de camada só existe em development e
  test. O benchmark de views confirma.

## Segurança

- Toda alteração de dados passa por um endpoint, com o `:auth`, o
  `authorize` e o `rate_limit` dele, inclusive as que partem de uma ação da
  view. Hoje uma ação pode chamar um repository sem nenhuma dessas
  proteções.
- **Tempo real sem vazamento:** o evento publicado não entra na view; ela
  roda o endpoint de novo, com o `:auth` e o `authorize`. Assinar o canal
  de outro cliente só revela que algo mudou, nunca o dado; quem quiser
  esconder até isso usa um nome de canal com um id que o cliente não
  adivinha.
- **`source` de componente:** roda com o principal do request e os plugins
  do endpoint, como o `call_endpoint`.
- O snapshot assinado e o `:csrf` das ações seguem como estão.

## Compatibilidade

Quebra o `boto-rb-web`: `Boto::PageEndpoint` sai, páginas voltam para
`views/` e o `mount` muda de assinatura.

**Versão (decidido):** major, a 2.0.0, junto com a 0057, com `BREAKING
CHANGE` e o guia de migração. O `boto-rb-web` segue o semver normal, como as
outras gems.

O CHANGELOG ganha, em `Changed`, a migração: mover o `mount` de cada página
para um endpoint com `returns`, mover a classe para `views/` (com o
`git mv` que o boot sugere) e trocar o acesso a operation e repository nas
ações por `call_endpoint`.

## Testes planejados

- Componente com `source`: o endpoint roda com o principal do request.
- `subscribe`: o aviso roda o endpoint de novo; um principal que perdeu a
  permissão recebe o 403 do endpoint, não o dado.
- `call_endpoint` no `mount` recusado.
- `source`: endpoint de outro projeto, verbo que não é `get`/`query`, sem
  `returns`, param obrigatório sem input e endpoint com `events`, cada um
  recusado no boot; 403 no aviso do `subscribe` mantém o estado.
- Página: GET com `Accept: text/html` renderiza com o retorno do endpoint;
  sem ele, JSON; `not_found` no endpoint vira a página de erro.
- `call_endpoint`: roda auth, `authorize` e `rate_limit`; 403 e 422 chegam
  como `EndpointError`; `reload` chama o `mount` de novo.
- Camada: operation e repository chamados na view levantam em
  development e test, e não em produção; `boto check` falha com arquivo e
  linha.
- Boot: view sem endpoint e endpoint sem view com template param com a
  mensagem certa.
- Os e2e do Playwright e o capítulo 9 do tutorial, refeitos.

## Alternativas descartadas

- **Manter o `PageEndpoint`:** a tela continua chamando o negócio direto,
  sem contrato nem as proteções do endpoint.
- **A view chamar o endpoint por HTTP:** um request a mais por página e
  por ação; no mesmo processo, o `call_endpoint` dá o mesmo isolamento.
- **Só o `boto check`, sem checagem em development:** a regra só seria
  vista ao rodar o check; o erro no momento da chamada ensina na hora.
- **Passar o `env` à view:** abriria de novo a porta para a view decidir
  com base no request, o que é papel do endpoint.
