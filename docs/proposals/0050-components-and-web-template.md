# 0050: views com estado e o template `web`

Status: aprovada (spike da fase 1 [concluído](../plans/2026-12-04-web-spike.md#resultado-do-spike); achados 1 a 3 decididos; fases 2 a 4 a planejar)

## Problema

O roadmap previa um template `web` com Hotwire (Turbo e Stimulus). Ele
resolve páginas renderizadas no servidor, mas não entrega o que queremos do
`web`:

- **Dinamismo de verdade:** menus, abas, filtros e campos que reagem a cada
  tecla, sem esperar o servidor, como num frontend em React.
- **Animações fáceis:** entrada e saída de elementos, listas que reordenam e
  troca de página animada, inclusive quando quem muda a tela é o servidor.
- **Uma linguagem só:** a lógica da tela em Ruby, perto das operations e dos
  schemas, sem um segundo projeto em TypeScript (para isso já existe o `spa`).

As alternativas avaliadas (Hotwire, htmx, Datastar, Inertia, estado em processo
com WebSocket) resolvem parte disso, mas nenhuma junta estado tipado em Ruby,
reação no navegador sem request e o modelo sem estado do Boto em produção
(vários processos, sem sticky session).

Esta proposta cria um renderizador próprio: **views** (páginas com rota) e
**componentes**, com estado, ações em Ruby e templates ERB, numa estrutura
inspirada no Angular e organizada como os endpoints. O que o template pode
fazer no navegador é compilado para JavaScript; o resto roda no servidor por
HTTP. O transporte é trocável, para que o WebSocket entre depois sem mudar a
API.

## API pública

### Onde ficam

```
apps/painel/src/views/
├── orders/                  # uma feature, como em src/endpoints/
│   ├── index.rb             # a view (página com rota)
│   ├── index.html.erb       # o template dela
│   ├── show.rb
│   └── show.html.erb
├── _components/             # componentes: nunca viram página
│   ├── cart.rb
│   ├── cart.html.erb
│   └── cart.css             # opcional: estilos só deste componente
└── _layouts/
    └── application.html.erb
```

- **`src/views/<feature>/<action>.rb` + `.html.erb`:** uma view por
  página, com a mesma estrutura de `src/endpoints/<feature>/<action>.rb`.
- **Pastas com `_` (`_components`, `_layouts`, `_shared`...):** ficam fora da
  descoberta e da verificação de views. Nada nelas vira rota; o `boto check`
  não cobra rota delas. Assim uma página `/components` pode morar em
  `src/views/components/` sem se misturar com os componentes.
- **Namespace:** como a pasta de middlewares (proposta 0039), `src/views/`
  carrega sob `Painel::Views`, para não colidir com o endpoint de mesmo nome.
  `_components/` é a exceção: carrega sob `Painel::Components`, fora de
  `Views`, para que um componente nunca caia no módulo de uma página. As
  outras pastas com `_` guardam só templates (layouts, partials); um `.rb`
  nelas é recusado no boot.

| Arquivo | Constante |
|---|---|
| `src/views/orders/show.rb` | `Painel::Views::Orders::Show` |
| `src/views/components/index.rb` | `Painel::Views::Components::Index` (a página `/components`) |
| `src/views/_components/cart.rb` | `Painel::Components::Cart` |
| `src/endpoints/orders/show.rb` | `Painel::Orders::Show` (sem mudança) |

- **`paths:` no Botofile:** ganha a chave `views` (proposta 0038).

### A view (página)

```ruby
# apps/painel/src/views/orders/show.rb
class Painel::Views::Orders::Show < Boto::View
  get "/orders/:id"
  param :id, Integer
  layout "application"

  state :order, Painel::OrderSchema, readonly: true
  state :note, String, required: false, max: 500

  def mount
    self.order = OrderRepository.find(id) or not_found
  end

  action def save_note
    SaveOrderNote.call(order_id: order.id, note:)
  end
end
```

```erb
<%# apps/painel/src/views/orders/show.html.erb %>
<h1>Pedido <%= order.number %></h1>

<boto-cart [customer_id]="order.customer_id" (checked_out)="note = ''"></boto-cart>

<textarea [(model)]="note"></textarea>
<button (click)="save_note" [disabled]="pending?(:save_note)">Salvar</button>
```

- **Rota e params como no endpoint:** `get "/orders/:id"` e `param :id,
  Integer`, com a mesma descoberta automática, versões (`views/v2/...`) e os
  mesmos plugins: `skip`, `authenticate`, `authorize`, `rate_limit`,
  `middleware`. Endpoints continuam para APIs no mesmo projeto.
- **`def mount`:** roda uma vez, no servidor, no primeiro render; carrega os
  dados a partir dos params. `not_found` e os erros do `Boto::Error` funcionam
  como no endpoint.
- **Navegação:** um `<a href>` para uma view do mesmo projeto troca de página
  sem recarregar (busca o HTML, faz o morph do `<body>` com View Transition e
  atualiza o histórico). `data-reload` força a navegação comum.

### O componente

```ruby
# apps/painel/src/views/_components/cart.rb
class Painel::Components::Cart < Boto::Component
  selector "boto-cart"

  input :customer_id, Integer

  state :open, Boto::Boolean, default: false
  state :items, [Painel::ItemSchema], default: []
  state :coupon, String, required: false
  state :discount, BigDecimal, default: 0
  state :error, String, required: false

  computed def total = items.sum(&:price) - discount

  action def apply_coupon
    self.error = nil
    return self.error = "Informe um cupom" if coupon.to_s.strip.empty?

    result = ApplyCoupon.call(code: coupon, customer_id:)

    if result.success?
      self.discount = result.value.amount
    elsif result.failure.code == :expired
      self.error = "Cupom expirado"
    else
      self.error = "Cupom inválido"
    end
  end

  action def checkout
    return self.error = "Carrinho vazio" if items.empty?

    order = PlaceOrder.call(customer_id:, items:).value!
    self.items = []
    emit :checked_out, order_id: order.id
  end
end
```

`Boto::View` é um `Boto::Component` com rota: as peças abaixo valem para os
dois.

| Peça | View | Componente | Para que serve |
|---|---|---|---|
| `get`/`post`... e `param` | sim | não | rota e params, como no endpoint |
| `layout` | sim | não | o layout de `_layouts/` (padrão `application`) |
| `selector "boto-cart"` | não | sim | o nome da tag que usa o componente |
| `input :nome, Tipo` | não | sim | valor que o pai passa, tipado e reativo |
| `state :nome, Tipo, default:` | sim | sim | estado reativo, o mesmo no navegador e no servidor |
| `computed def` | sim | sim | valor derivado, em Ruby |
| `action def` | sim | sim | o que roda no servidor (banco, operations, regras) |
| `arg :nome, Tipo` | sim | sim | tipo de um argumento da `action def` logo abaixo |
| `emit :evento, **dados` | não | sim | avisa um evento ao pai, que ouve com `(evento)` |
| `def mount` | sim | sim | carga inicial, no servidor |
| `subscribe { "canal" }` | sim | sim | atualizações ao vivo: o evento refaz o `mount` (veja abaixo) |

- **`state`:** vive no navegador como um signal e vai ao servidor junto com
  cada ação. Um valor que o navegador mudou chega à ação como entrada não
  confiável, já validado pelo tipo, como o corpo de um request.
  `readonly: true` marca o que só o servidor pode mudar (conferido pela
  assinatura do snapshot). Os tipos e as opções são os do `Boto::Schema`.
- **`computed def`:** um método normal, lido no template como valor. Se o
  corpo cabe no subconjunto que vira JavaScript (veja abaixo), é recalculado
  no navegador, sem request. Se não cabe, roda no servidor a cada render e a
  cada ação; quando um state que ele leu muda só no navegador, o runtime pede
  o recálculo (um request leve, com debounce).
- **`action def`:** sempre roda no servidor, com Ruby sem restrição. Só os
  métodos marcados com `action` podem ser chamados pelo navegador. A resposta
  leva só os states que mudaram e os eventos emitidos.
- **`arg`:** os argumentos de uma ação chegam do navegador, então cada keyword
  da `action def` declara o tipo numa linha `arg` logo acima, como o `param`
  acima do `call` no endpoint (mesmos tipos e opções). Os `arg` se juntam à
  próxima `action def`; keyword sem `arg`, ou `arg` sem keyword, é erro no
  boot. Valor inválido dá 422 antes de a ação rodar.

  ```ruby
  arg :index, Integer, min: 0
  action def remove(index:)
    self.items = items.reject.with_index { _2 == index }
  end
  ```
- **`input`:** o valor que o pai passa com `[input]="expr"`. Quando a
  expressão muda no navegador, o input do filho (um signal) muda junto e o
  filho re-renderiza na hora; em seguida o runtime pede um refresh do filho
  com os inputs novos (debounce de 100 ms), e o servidor os coage como
  entrada não confiável, roda o `refresh` (por padrão o `mount`) e devolve um
  snapshot novo. Se a expressão do pai fica no servidor, o filho muda quando
  o bloco do pai é renderizado de novo.
- **Operations e repositories** são chamados pela constante, como num
  endpoint (`ApplyCoupon.call(...)` resolve no namespace do projeto). O
  isolamento entre projetos vale igual.

#### Ações no servidor

- **Uma rota por projeto:** toda ação e todo refresh vão a
  `POST <base>/_boto/web`, e o canal ao vivo é `GET <base>/_boto/web/events`
  (SSE). `<base>` é a raiz do projeto (com gateway, `/painel`); o prefixo
  `_boto` é o mesmo do `_boto/rum` do spa e fica fora das rotas do usuário.
- **O envelope leva o contexto:** o snapshot da view (classe, params e states
  `readonly`, assinado), o caminho do componente na árvore com o snapshot
  dele (inputs e states), os states que o navegador mudou, o nome da ação e
  os argumentos.
- **A pilha é a da view:** o `Dispatcher` confere a assinatura, monta a view
  a partir do snapshot (sem rodar o `mount`) e passa pela pilha de endpoint
  dela (`:auth`, `authorize` com os params assinados, `:rate_limit`,
  `middleware`) antes de chamar a ação no componente. Um componente usado em
  várias views segue a pilha da view onde está naquele momento.
- **Plugins globais** (`:hosts`, `:sessions`, `:csrf`) valem como em qualquer
  request, porque a rota é uma rota comum do projeto.

### O template

```erb
<%# apps/painel/src/views/_components/cart.html.erb %>
<section>
  <button (click)="open = !open" [attr.aria-expanded]="open">
    Carrinho (<%= items.size %>)
  </button>

  <% if open %>
    <aside animate.enter="slide-in" animate.leave="slide-out">
      <% if items.empty? %>
        <p>Carrinho vazio</p>
      <% else %>
        <% items.each do |item| %>
          <p [track]="item.id" animate.enter="fade-in">
            <%= item.name %> - <%= currency(item.price) %>
          </p>
        <% end %>

        <input [(model)]="coupon" (keyup.enter)="apply_coupon" placeholder="Cupom">
        <button (click)="apply_coupon" [disabled]="pending?(:apply_coupon)">Aplicar</button>

        <% if error %>
          <p class="error" animate.enter="shake"><%= error %></p>
        <% end %>

        <strong>Total: <%= currency(total) %></strong>
        <button (click)="checkout" [disabled]="pending?(:checkout)">
          <%= pending?(:checkout) ? "Enviando..." : "Fechar pedido" %>
        </button>
      <% end %>
    </aside>
  <% end %>
</section>
```

O ERB continua ERB: `<%= %>` escapa, os blocos são o `if`/`elsif`/`else`/
`unless`/`each`/`each_with_index` do Ruby. As expressões dos atributos também
são Ruby.

| O quê | Sintaxe | Exemplo |
|---|---|---|
| Evento | `(evento)` | `(click)="open = !open"` |
| Ação | `(evento)="ação"` ou com argumentos | `(click)="remove(index: i)"` |
| Dado do evento | `event` | `(input)="query = event.value"` |
| Modificadores | `.prevent`, `.stop`, `.enter`, `.esc`, `.debounce.N` | `(submit.prevent)="save"` |
| Propriedade | `[prop]` | `[disabled]="items.empty?"` |
| Classe, estilo, atributo | `[class.x]`, `[style.x]`, `[attr.x]` | `[class.active]="open"` |
| Várias classes | `[class]` com Hash | `[class]="{ 'w-1/2' => open, 'hover:bg-red-500' => error }"` |
| Duas vias | `[(model)]` | `<input [(model)]="coupon">` |
| Item de lista | `[track]` | `<li [track]="item.id">` |
| Componente filho | a tag do `selector` | `<boto-cart [customer_id]="user.id" (checked_out)="count = 0">` |
| Carregando | `pending?(:ação)` | `[disabled]="pending?(:checkout)"` |
| Biblioteca de JS | `hook="nome"` | `<canvas hook="chart">` |

#### Direção dos dados

`[ ]` e `( )` dizem a direção do dado, não se o nome é um `state`:

| Sintaxe | Direção | O lado direito é |
|---|---|---|
| `[x]="expr"` | do template para o elemento ou o filho | expressão só de leitura: o valor da propriedade ou do `input :x` do filho |
| `(evento)="comando"` | do elemento ou do filho para o template | um comando: uma ação ou uma atribuição a um `state` do dono do template |
| `[(model)]="s"` | as duas | atalho de `[value]="s"` com `(input)="s = event.value"` |

- **Um comando por `(evento)`:** uma ação (`add_to_cart(**event)`) ou uma
  atribuição (`selected_id = event.id`). Dois comandos separados por `;` são
  recusados no boot; mais de um passo vira uma `action def`.
- **Quem muda o quê:** à esquerda do `=`, o nome é sempre um `state` do dono
  do template (a view ou o componente do `.html.erb`). O pai nunca atribui ao
  state do filho: passa um `[input]`, e o filho decide o que faz com ele.

Exemplo: o filho avisa com `emit` e o pai reage com uma ação própria.

```ruby
# src/views/_components/product_card.rb
class Painel::Components::ProductCard < Boto::Component
  selector "boto-product-card"
  input :product, Painel::ProductSchema
  state :quantity, Integer, default: 1, min: 1, max: 99

  action def add
    emit :added, product_id: product.id, quantity:
    self.quantity = 1
  end
end
```

```erb
<%# src/views/products/index.html.erb %>
<% products.each do |product| %>
  <boto-product-card [track]="product.id" [product]="product"
                     (added)="add_to_cart(**event)"></boto-product-card>
<% end %>
```

```ruby
# src/views/products/index.rb (trecho)
arg :product_id, Integer
arg :quantity, Integer, min: 1, max: 99
action def add_to_cart(product_id:, quantity:)
  product = products.find { _1.id == product_id } or return
  # ... soma a linha no cart ...
  self.last_added = product.name
end
```

Os dados do `emit` chegam ao pai como entrada não confiável, como qualquer
argumento de ação vindo do navegador: a ação busca no servidor o que importa
(o produto sai de `products`, `readonly` e assinado, não do evento).

#### O que reage no navegador

O servidor lê o template e o corpo dos `computed def` com o Prism (o parser
do Ruby 3.4) e decide, bloco a bloco. **A regra é o tipo:** o compilador
conhece o tipo de cada expressão pelos `state`, `input`, `param` e schemas, e
só leva para o navegador o que consegue tipar do começo ao fim.

- **Dentro do subconjunto:** a expressão vira JavaScript e reage no
  navegador, sem request:
  - **Leitura:** `state`, `input`, `param`, `computed` e os campos declarados
    no schema deles (`item.name`, `order.customer.email`), conferidos no boot;
  - **Operadores:** literais (inclusive Hash e Array), comparações, `&&`,
    `||`, `!`, aritmética, ternário e interpolação de string;
  - **Coleções:** `nil?`, `empty?`, `any?`, `none?`, `all?`, `size`,
    `length`, `count`, `include?`, `first`, `last`, `each`,
    `each_with_index`, e `sum`, `map`, `select`, `reject`, `find`, `count`,
    `any?`, `all?` e `sort_by` com `&:campo` ou um bloco de uma expressão
    (`{ _1.price * _1.qty }`, `{ |i| i.active }`);
  - **Strings:** `strip`, `upcase`, `downcase`, `start_with?`, `end_with?` e
    `to_s`;
  - **Decimais:** `BigDecimal` vira `BigInt` com escala no runtime (a escala
    vem do `scale:` do schema, proposta 0049), sem `float`: `+`, `-`, `*` e
    comparações entram; `/` fica no servidor;
  - **O resto:** atribuição a um `state` (só em eventos), `pending?` e os
    helpers marcados como de cliente.
- **Fora do subconjunto:** constantes (repositories, operations), métodos não
  listados e qualquer expressão de tipo desconhecido. O bloco fica no
  servidor; quando um state que ele lê muda, o runtime pede o render só
  daquele bloco.

Nada quebra fora do subconjunto: só passa a existir um request no meio.
`boto check` lista os blocos que dependem do servidor, com arquivo e linha.

#### Helpers

`currency`, `number`, `date`, `time`, `pluralize` e `truncate` vêm com a gem e
valem dos dois lados. O projeto cria os seus em `src/helpers/`:

```ruby
# apps/painel/src/helpers/money.rb
module Painel::Helpers::Money
  extend Boto::Helper

  client def brl(value) = "R$ #{number(value, precision: 2)}"
  def status_label(order) = I18n.t("orders.status.#{order.status}")
end
```

- **Declaração:** `extend Boto::Helper` dá o `client`; o gerador já escreve.
  Um módulo de `src/helpers/` sem ele é recusado no boot.
- **Onde valem:** todos os módulos de `src/helpers/` do projeto entram
  sozinhos nos templates das views e dos componentes dele, sem `include`. Os
  de outro projeto não entram (o isolamento vale igual).
- **Cliente ou servidor:** um helper com `client` precisa caber no
  subconjunto, e o compilador confere no boot; ele vira JavaScript e reage no
  navegador. Sem `client`, o helper roda só no servidor, e o bloco que o usa
  fica no servidor.
- **Nomes:** dois helpers com o mesmo nome, ou um helper do projeto com o
  nome de um de série, são recusados no boot com os dois arquivos, sem
  sobrescrever em silêncio.

#### Animações

- **Entrada e saída:** `animate.enter="classe"` e `animate.leave="classe"`,
  aplicadas quando o elemento entra ou sai, inclusive quando quem o tira é o
  servidor. O runtime espera a transição acabar antes de remover. O valor é
  uma lista de classes, então serve uma animação pronta ou classes do
  Tailwind (`animate.enter="transition duration-200 starting:opacity-0"`).
- **Prontas:** `fade-in`, `fade-out`, `slide-in`, `slide-out`, `scale-in`,
  `scale-out` e `shake`, num CSS que vem com a gem.
- **Listas:** com `[track]`, inserir, remover e reordenar animam sozinhos
  (FLIP).
- **Navegação:** a troca de página usa a View Transitions API quando o
  navegador tem.
- **Bibliotecas:** `hook="chart"` liga o elemento a
  `src/assets/hooks/chart.js`, que exporta `mounted`, `updated` e `removed`.
  O morph não mexe dentro dele.

#### Estilos

O `.css` ao lado de uma view ou de um componente vale só para ele: o
compilador acrescenta um atributo de escopo ao HTML e aos seletores, como o
Angular faz. `src/assets/application.css` é o CSS global.

`[class]="{ 'nome' => condição }"` liga várias classes de uma vez e aceita
qualquer nome, inclusive com `:` e `/` (`hover:bg-red-500`, `w-1/2`), que não
cabem no nome de um atributo `[class.x]`. O Hash é literal, então o compilador
o leva para o subconjunto.

#### Tailwind

Opcional, sem Node: `boto add web painel --css tailwind` usa o binário do
Tailwind 4 pela gem `tailwindcss-ruby`.

```css
/* apps/painel/src/assets/application.css */
@import "tailwindcss";
@source "../views";
@source "../helpers";
```

- **Classes:** escritas literais no template (`class`, `[class.x]`, as chaves
  do `[class]` e o `animate.enter`), o scanner do Tailwind as encontra. Classe
  montada por interpolação (`"bg-#{cor}-500"`) não é encontrada; o `boto
  check` avisa quando vê uma.
- **CSS com escopo:** com Tailwind ligado, o `.css` de uma view ou de um
  componente passa pelo Tailwind antes do escopo, então `@apply` funciona. O
  arquivo começa com `@reference "../../assets/application.css"` (o gerador
  já escreve). O recomendado continua sendo as classes no template e o `.css`
  só para o que o Tailwind não cobre.
- **Em development:** o `boto run` sobe o `tailwindcss --watch` ao lado do
  servidor, só com um processo, como o Vite do spa.
- **No deploy:** o `boto deploy prepare` gera o CSS minificado; o Dockerfile
  não ganha estágio Node.

### Atualizações ao vivo

```ruby
class Painel::Views::Orders::Index < Boto::View
  get "/orders"
  param :store_id, Integer

  state :orders, [Painel::OrderSchema], default: [], readonly: true

  subscribe { "orders:#{store_id}" }

  def mount
    self.orders = OrderRepository.where(store_id:)
  end
end
```

**O evento só avisa; o servidor recarrega.** Um
`publish("orders:1", :order_placed, order)` em qualquer lugar da solution (o
pub/sub das propostas 0043 e 0044) faz o runtime pedir um *refresh*:

- **Refresh:** o servidor roda o `mount` de novo, com os params assinados no
  snapshot, e devolve só os states que mudaram; o morph com `[track]` anima
  entradas, saídas e reordenação.
- **O dado do evento não entra no state:** é só o sinal. Nada vindo do
  navegador vira dado do canal e nenhuma ação fica exposta para isso.
- **Rajadas:** eventos em sequência viram um refresh só (debounce de 100 ms).
- **States que o `mount` não atribui** (a nota que o usuário está digitando,
  um menu aberto) ficam como estão.
- **`def refresh` (opcional):** substitui o `mount` no refresh quando a carga
  inicial é pesada e a atualização pode ser menor.

O custo é uma consulta por cliente a cada evento (depois do debounce). Nada
fica guardado no servidor entre requests. Um modo com patch pelo dado do
evento pode entrar depois sem mudar esta API.

### Transporte trocável (pronto para WebSocket)

Hoje: **HTTP para as ações e SSE para o ao vivo.** O WebSocket fica para uma
proposta futura, mas o desenho já separa o protocolo do transporte:

- **Protocolo único:** as mensagens (chamar ação, resposta com states e
  eventos, render de bloco, evento de canal, erro) são envelopes JSON
  versionados (`Boto::Web::Protocol`), iguais em qualquer transporte.
- **No servidor:** `Boto::Web::Dispatcher` recebe um envelope e devolve um
  envelope, sem saber de onde veio. `Transports::Http` (o POST das ações) e
  `Transports::Sse` (os canais) são adaptadores finos; um
  `Transports::WebSocket` futuro vai chamar o mesmo `Dispatcher`.
- **No navegador:** o runtime fala com uma interface `Transport`
  (`send(envelope)`, `subscribe(canal, handler)`, `close()`). A
  implementação HTTP+SSE é a de agora; a de WebSocket entra sem mudar
  diretivas, signals nem morph.
- **Leitura do SSE:** por `fetch` e `getReader`, como o `events.ts` do spa,
  e não pelo `EventSource` (que não ouve eventos nomeados sem saber os nomes
  antes). Assim o canal ao vivo usa `event:` nomeado como o SSE do core
  (propostas 0043 e 0044), reconecta com `Last-Event-ID` e manda o header do
  CSRF. O leitor segue as mesmas regras do `events.ts` do spa, conferidas
  pelos mesmos casos de teste.
- **Estado:** o snapshot assinado vale nos dois transportes, então o
  WebSocket não obriga sticky session. Guardar o estado na conexão pode ser
  uma opção dele no futuro, não uma exigência.
- **Escolha:** `app.web transport:` no `config/app.rb` fica reservado (hoje só
  `:http`).

### Testes

Views e componentes são testados em Ruby, sem navegador:

```ruby
cart = Painel::Components::Cart.build(customer_id: 1, items: [item])
cart.coupon = "BLACK10"
cart.apply_coupon
assert_equal BigDecimal("10"), cart.discount

page = Painel::Views::Orders::Show.build(id: order.id) # roda o mount
assert_equal order.number, page.order.number
```

`Boto::Component.render(cart)` devolve o HTML para conferir o template.

### CLI e template

- `boto add web painel`: cria o projeto com `src/views/home/index.rb` e
  `index.html.erb`, `src/views/_components/`, `src/views/_layouts/
  application.html.erb`, `src/helpers/`, `src/assets/` (CSS global e
  hooks), `config/plugins.rb` com `:health`, `:hosts`, `:sessions`, `:csrf` e
  `:secure_headers`, Gemfile e Dockerfile. `--css tailwind` acrescenta a gem
  `tailwindcss-ruby` e o `application.css` com `@import "tailwindcss"`.
- `boto g view <projeto> <feature>/<action> [<verbo> <rota>]`: gera a view, o
  template e o teste. Sem rota, deduz pela ação como o `boto g endpoint`
  (`orders/index` -> `GET /orders`, `orders/show` -> `GET /orders/:id`).
- `boto g component <projeto> <nome> [state:tipo ...]`: gera em
  `src/views/_components/`.
- `boto check`: view sem rota fora de pasta `_`, componente com rota,
  pasta `src/components/` no topo (colide com `Projeto::Components`),
  `selector` repetido, rota de view em conflito com endpoint, blocos que
  dependem do servidor, helpers de cliente fora do subconjunto e, com
  Tailwind, classes montadas por interpolação.

## Estrutura

- **Gem nova `boto-rb-web`:**
  - `Boto::Component` e `Boto::View` (DSL e `Definition` montada no boot);
    a `View` reaproveita as rotas e os params do `Boto::Endpoint`;
  - `Boto::Web::Compiler` (ERB + Prism): partes fixas e dinâmicas,
    subconjunto, JavaScript gerado, mapa de dependências e escopo dos estilos;
  - `Boto::Web::Snapshot`: serializa o estado pelos schemas e assina com
    HMAC-SHA256 do OpenSSL (`Boto::Security::Secrets.equal?` na conferência);
  - `Boto::Web::Protocol` e `Boto::Web::Dispatcher` (independentes de
    transporte) e `Boto::Web::Transports::Http` e `::Sse`;
  - `Boto::Helper` (o `client` dos helpers do projeto), `Boto::Web::Helpers`
    (os de série) e `Boto::Web::Assets` (runtime, CSS
    das animações e importmap);
  - `Boto::Web::Tailwind`: chama o binário da `tailwindcss-ruby` (gem
    opcional, do projeto) no build e no `--watch`;
  - `assets/boto-web.js`: o runtime (signals, diretivas, morph que preserva
    foco, cursor, estado local e animações, transições, FLIP, navegação,
    hooks e a interface `Transport`), sem dependências e servido pela gem.
- **`boto-rb` (core):** a chave `views` no `ProjectLayout` e no `paths:`,
  e o loader com `src/views/` sob `Projeto::Views` e `src/views/_components/`
  sob `Projeto::Components` (o mesmo mecanismo da pasta de middlewares).
- **`boto-rb-security`:** plugins `:sessions` (cookie assinado e
  criptografado, AES-256-GCM), `:csrf` (token por sessão, mascarado, mais o
  `Origin`) e `:secure_headers` (CSP compatível com o runtime, sem
  `unsafe-eval`).
- **`boto-rb-cli`:** template `web`, geradores `view` e `component`, avisos
  do `boto check` e o reload em development para views, templates e estilos.

## Fases

1. **Spike (fora das gems publicadas, numa pasta `spikes/web/`):**
   1. modal e abas só com state no navegador, `if`/`else` e
      `animate.enter`/`leave`, sem nenhum request;
   2. carrinho com `action`, `computed def` no subconjunto e atualização
      otimista;
   3. lista ao vivo por SSE com refresh do `mount`, `each` e `[track]`
      animando entrada, saída e reordenação;
   4. morph preservando foco, cursor, state local e uma animação em andamento;
   5. um bloco fora do subconjunto caindo para o servidor;
   6. o runtime falando só com a interface `Transport` (um transporte falso
      em memória nos testes prova a troca);
   7. Tailwind 4 pelo binário: classes do `[class]` com Hash encontradas pelo
      scanner e `@apply` num `.css` com escopo.

   Métricas: latência de uma ação, tamanho do runtime (meta: até 15 KB
   comprimido), animações a 60 fps durante o morph. **Ponto de decisão:** se
   o spike falhar num desses casos, a proposta volta para revisão antes de
   qualquer plano.
2. **Gem `boto-rb-web` e o core:** views, componentes, loader, compilador,
   snapshot, protocolo, ações, helpers, testes em Ruby.
3. **Runtime completo:** navegação, layouts, estilos com escopo, hooks,
   `subscribe`.
4. **Plugins de segurança, template `web`, geradores, `boto check`, site e um
   capítulo no tutorial.** Marcado como experimental até a 1.0.

Fase do roadmap: **Fase 3**, no lugar do template `web` com Hotwire. O
transporte WebSocket fica para uma proposta da v2.

## Performance

- **Boot:** compilação dos templates (ERB e Prism), dos estilos e dos helpers
  de cliente, uma vez por arquivo, com cache; em development, o reload
  recompila só o arquivo que mudou. As definições e as rotas das views entram
  no roteador radix compilado, como os endpoints.
- **Render de página:** render ERB comum mais o snapshot (serialização pelo
  schema e um HMAC).
- **Ação:** um POST pela pilha do projeto, conferência do HMAC, coerção dos
  states mudados, a ação, e a resposta só com o que mudou. Nada de estado
  guardado entre requests.
- **Navegador:** o que está no subconjunto não faz request; o runtime
  atualiza só os nós que dependem do state que mudou (o mapa vem do
  compilador).
- **Medição:** cenários novos no `benchmarks/` (render de página e ação), e o
  tamanho do runtime na CI.

## Segurança

- **Chave:** `BOTO_SECRET_KEY`, lida do env do projeto como as outras
  variáveis (`.env*`). Em produção é obrigatória: sem ela, o boot falha. Em
  development, o `boto run` gera uma na primeira vez e a grava no
  `.env.development.local` do projeto, que fica fora do git; assim reiniciar
  o servidor não invalida as páginas abertas. Cada uso tem uma subchave
  própria, derivada com HKDF do OpenSSL (`snapshot`, `sessions`), para que a
  chave do snapshot nunca seja a do cookie. Quando as credentials
  criptografadas chegarem, `Boto.credentials.secret_key` vence o env.
- **Snapshot:** HMAC-SHA256 com a subchave `snapshot`, com o id do componente
  e a hora de emissão; expira (padrão 12 h, `app.web snapshot_ttl:`). Toda
  resposta de ação e de refresh leva um snapshot novo, então uma página em uso
  nunca vence; só vence a que ficou parada.
- **Snapshot inválido ou vencido:** a ação dá 400, sem rodar. O runtime busca
  a página de novo (o `mount` roda, com params e states `readonly` frescos),
  reaplica os states que o navegador tinha mudado (como entrada não
  confiável, coagidos pelos tipos, como em qualquer ação) e repete a ação uma
  vez. O usuário não perde o que digitou; se a segunda tentativa falhar, o
  erro aparece como o de qualquer ação.
- **O state é visível ao usuário:** ele vai para o navegador. Segredo nunca
  entra num `state`; a documentação e o `boto check` (states com nomes como
  `password`, `token` e `secret`) avisam.
- **Entrada do navegador:** states mudados pelo cliente, argumentos de ação
  (pelos `arg`) e inputs de filho num refresh são coagidos pelos tipos (422
  quando inválidos). `readonly` só muda pelo servidor. Só `action def` é
  chamável.
- **CSRF:** toda ação e todo formulário exigem o token do `:csrf`; o template
  `web` liga o plugin. No WebSocket futuro, o token vai no handshake.
- **Auth:** as ações e o refresh passam pela mesma pilha da view (`:auth`,
  `authorize` com os params assinados, `:rate_limit`); a ação de um
  componente herda a da view onde ele está (veja Ações no servidor).
- **XSS:** `<%= %>` escapa no servidor, e o runtime escreve texto com
  `textContent`. `[attr.href]`/`[attr.src]` recusam `javascript:`. Sem
  `eval`/`new Function`: funciona com CSP sem `unsafe-eval`.
- **Criptografia:** só OpenSSL e `Rack::Utils.secure_compare`.

## Compatibilidade

- Gem nova e template novo: minor. A pasta `src/views/` só é carregada sob
  `Projeto::Views` em projetos com a `boto-rb-web`; nos outros, nada muda.
- O `CLAUDE.md` e o roadmap trocam "template `web` (Hotwire)" por este
  desenho. Os nomes `:sessions`, `:csrf` e `:secure_headers` (já reservados)
  ganham conteúdo.
- O CHANGELOG registra cada fase. A API fica marcada como experimental até a
  1.0: pode mudar em minor, com aviso no CHANGELOG.

## Testes planejados

- **Loader e layout:** `src/views/orders/show.rb` vira
  `Painel::Views::Orders::Show`; `_components/cart.rb` vira
  `Painel::Components::Cart`; `src/views/components/index.rb` vira
  `Painel::Views::Components::Index` sem colidir; pastas `_x` fora da
  descoberta; `.rb` numa pasta `_x` que não seja `_components` recusado;
  `paths: { views: }`.
- **Compilador:** cada construção do subconjunto vira o JavaScript esperado;
  campos de schema inexistentes recusados no boot; decimais com `BigInt` sem
  perder centavos; expressões de tipo desconhecido caem para o servidor; mapa de dependências; erros com
  arquivo e linha; escopo de estilos.
- **View e componente:** DSL e validações no boot (tipos, `selector`
  repetido, componente com rota, `action` com nome de `state`, keyword sem
  `arg` e `arg` sem keyword); `build`, `mount`, ações com `arg` (422 com
  valor inválido), `computed def`, `emit`; input de filho mudado no navegador
  re-renderiza o filho e pede o refresh com o input coagido.
- **Snapshot:** assinatura, adulteração, expiração, renovação a cada
  resposta, `readonly`, coerção dos states mudados, params da view assinados;
  o vencido reaplica os states mudados e repete a ação uma vez.
- **Chave:** boot de produção sem `BOTO_SECRET_KEY` falha; em development é
  gerada uma vez no `.env.development.local`; subchaves diferentes para
  snapshot e sessions.
- **Helpers:** entram sozinhos nos templates do projeto; módulo sem
  `extend Boto::Helper`, nome repetido e `client` fora do subconjunto
  recusados no boot.
- **Refresh:** o evento refaz o `mount` (ou o `refresh`), devolve só o que
  mudou, preserva os states que o `mount` não atribui e ignora o dado do
  evento.
- **Protocolo e dispatcher:** os envelopes, independentes do transporte;
  `Transports::Http` e `::Sse` pela pilha Rack (`Rack::MockRequest`): CSRF,
  auth, `authorize`, rate limit, 400 e 422.
- **Leitor de SSE:** eventos nomeados, `Last-Event-ID` na reconexão e os
  mesmos casos do parser do `events.ts`.
- **Runtime:** testes de unidade do JavaScript com o test runner do Node na
  CI do repositório (só para o desenvolvimento do Boto; o usuário não precisa
  de Node), com um transporte falso, e um teste de ponta a ponta num navegador
  headless com os casos do spike.
- **CLI:** template `web`, geradores e avisos do `boto check`.

## Decisões para revisão

1. **Estilos:** `.css` ao lado com escopo automático (recomendado) ou só CSS
   global.
2. **Helpers de cliente do projeto** em `src/helpers/` com `client def`
   (recomendado) ou só os helpers de série.
3. **Namespace `Projeto::Views`** para não colidir com os endpoints
   (recomendado), em vez de raiz como `src/endpoints/`; componentes em
   `Projeto::Components`, fora das páginas.
4. **`src/assets/`** para o CSS global e os hooks (recomendado), ou
   `public/`, que é pasta reservada e servida como está, sem passar pelo
   Tailwind nem pelo importmap.
5. **Nome da gem:** `boto-rb-web` (recomendado), ou `boto-rb-views`, mais
   preso ao nome da peça e menos ao template.
6. **Tailwind opcional** com `--css tailwind` (recomendado) ou ligado por
   padrão no template `web`.

## Alternativas descartadas

- **Hotwire (Turbo e Stimulus):** duas peças para aprender, a lógica de tela
  em JavaScript e sem estado tipado em Ruby.
- **htmx:** simples, mas sem estado no cliente; o dinamismo viria de Alpine ou
  JavaScript solto.
- **Datastar:** próximo do que queremos, mas novo, com API mudando e lógica em
  expressões JavaScript.
- **Inertia:** precisa de Node e se sobrepõe ao template `spa`.
- **Estado em processo com WebSocket como único modelo:** brigaria com o
  deploy sem estado e com vários processos; o WebSocket entra depois como
  transporte, sobre o mesmo snapshot.
- **Estado no servidor num store (Redis):** exige store compartilhado e
  expiração, e quebra quando ele some.
- **Ruby no navegador (ruby.wasm):** vários MB e inicialização lenta.
- **Linguagem própria de expressões (`{{ }}`):** um segundo idioma no
  template; o Ruby com o subconjunto compilado evita isso.
- **Alpine para a camada local:** a integração com o morph é justamente o
  ponto difícil; um runtime próprio controla os dois lados.
- **`src/components/` e `route` no componente:** separaria páginas e
  endpoints em estruturas diferentes; `src/views/<feature>/<action>` espelha
  `src/endpoints/`.
- **`inject`:** cria métodos com nomes implícitos (e colide com ações);
  chamar pela constante, como no endpoint, é mais claro.
- **`output` declarado:** `emit` na ação e `(evento)` no pai bastam.
