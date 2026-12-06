---
title: Views e componentes
parent: Guia
lang: pt-BR
permalink: /guide/views/
nav_order: 17
---

# Views e componentes

Views são páginas com rota e componentes são pedaços de tela reutilizáveis. Os dois têm estado reativo, ações que rodam no servidor e um template ERB. O que o template consegue ler no navegador vira JavaScript e reage sem request; o resto roda no servidor. Esta página cobre a pasta de um projeto web, a DSL, o template, os helpers, as animações, os estilos, o ao vivo, os testes e a segurança.

Experimental: a API de views e componentes pode mudar em uma versão menor, com aviso no CHANGELOG, até a 1.0.
{: .warning }

## Criando um projeto web

```bash
boto add web painel
boto add web painel --css tailwind
```

O template `web` gera uma página `home` com um contador, um layout e os plugins de segurança em `config/plugins.rb`. `--css tailwind` acrescenta a gem `tailwindcss-ruby` e um `application.css` com `@import "tailwindcss"`. Sem a opção, o CSS é o global comum.

## Pastas e namespaces

Uma página é um endpoint: um `Boto::PageEndpoint` em `endpoints/`, com a rota, os params, o `authorize`, os estados e as ações. A view é só o template, em `views/`. A cadeia é repository -> operation -> endpoint -> view: o repository lê os dados, a operation guarda as regras, o endpoint carrega e roda as ações, e o template desenha o resultado. Nada em `views/` é Ruby.

```
apps/painel/src/
├── endpoints/
│   ├── orders/
│   │   └── index.rb            # Painel::Orders::Index, a page (Boto::PageEndpoint)
│   └── home/
│       └── index.rb
├── views/
│   ├── orders/
│   │   ├── index.html.erb      # the template of the page
│   │   └── index.css           # optional: style only for this page
│   ├── home/
│   │   └── index.html.erb
│   ├── _components/
│   │   ├── cart.html.erb       # the template of the component
│   │   └── cart.css            # optional: style only for this component
│   └── _layouts/
│       └── application.html.erb
├── components/
│   └── cart.rb                 # Painel::Components::Cart
├── helpers/                    # modules with extend Boto::Helper
└── assets/
    ├── application.css         # global CSS
    └── hooks/                  # JavaScript modules (see Animations)
```

- Cada página é um `Boto::PageEndpoint` em `endpoints/`, na mesma pasta e no mesmo namespace dos endpoints JSON: `endpoints/orders/index.rb` vira `Painel::Orders::Index`. O template é o arquivo de mesmo caminho em `views/`, com `.html.erb` no lugar de `.rb`: `views/orders/index.html.erb`. O `.css` escopado também fica em `views/`, ao lado do template.
- `views/` guarda só templates (`.html.erb`) e estilos (`.css`). Um `.rb` ali impede o boot com `Boto::ViewsLayoutError`, que lista o `git mv` a rodar para cada arquivo.
- Uma página sem template impede o boot, e um template que nenhuma página renderiza gera um aviso no `boto check`.
- Os componentes ficam em `components/`, sob `Painel::Components`, e o template e o estilo deles ficam em `views/_components/`. Um componente nunca vira página.
- A pasta `_layouts/` guarda os layouts. Um componente nunca tem rota.
- Um componente e uma pasta de página com o mesmo nome não colidem: cada um tem o seu namespace.

## A página

Uma página é uma subclasse de `Boto::PageEndpoint`, com rota, params e estados. O template de `boto add web` traz um contador:

```ruby
# frozen_string_literal: true

# A page with one state and one action: the browser sends the click, the server changes the count.
class Painel::Home::Index < Boto::PageEndpoint
  get "/"

  state :count, Integer, default: 0

  arg :by, Integer
  action def bump(by:)
    self.count = count + by
  end
end
```
{: data-file="apps/painel/src/endpoints/home/index.rb" }

```erb
<h1>Counter</h1>
<p>Count: <%= count %></p>
<button (click)="bump(by: 1)">Add one</button>
```
{: data-file="apps/painel/src/views/home/index.html.erb" }

- **Rota e params:** `get`, `post`, `put`, `patch`, `delete` e `query`, com `param`, como no endpoint.
- **`mount`:** roda uma vez no servidor, na primeira renderização, e carrega os dados a partir dos params. Um `not_found` levanta o mesmo erro que no endpoint.
- **`title`:** uma página pode definir o método `title`, que vai ao `<title>` do layout. Sem ele, o título é o nome do projeto.
- **`layout`:** `layout :nome` escolhe o layout de `_layouts/` (o padrão é `application`); `layout false` renderiza sem layout.

## Request, sessão e cookies

Uma página lê o request do navegador, como um endpoint:

```ruby
# frozen_string_literal: true

module Shop
  module Preferences
    # The currency is a cookie the page writes: the choice comes back on the next visit.
    class Show < Boto::PageEndpoint
      get "/preferences"

      state :currency, String

      def mount
        self.currency = request.cookies.fetch("currency", "BRL")
      end

      arg :code, String
      action def choose(code:)
        set_cookie "currency", code
        self.currency = code
      end
    end
  end
end
```
{: data-file="gems/boto-rb-web/test/e2e/fixture/apps/shop/src/endpoints/preferences/show.rb" }

- **`request`:** um `Rack::Request`, com `request.cookies`, `request.get_header` e `request.session` (a sessão do `:sessions`, quando o plugin está ligado).
- **`principal`:** o que o `:auth` autenticou, ou `nil`.
- **`env`:** o env Rack do request.
- **`set_cookie(nome, valor, **opções)` e `delete_cookie(nome, **opções)`:** a resposta leva o `set-cookie`. As opções são as do `Rack::Utils.set_cookie_header` (`max_age:`, `expires:`, `path:`, `domain:`, `same_site:`, `http_only:`, `secure:`), e os padrões são `http_only: true`, `same_site: :lax`, `path: "/"` e `secure:` em HTTPS. O cookie da sessão do `:sessions` é recusado.

O request é sempre o atual: o `GET` da página no primeiro `mount`, e o `POST <base>/_boto/web` nas ações, refreshes e blocos do servidor. Os dois vêm do mesmo navegador, com os mesmos cookies, pelos plugins da página.

Componentes não têm request: o que um componente precisa saber do usuário chega como input, vindo da página. Um `param` ou `state` chamado `env` é recusado.

## Componentes

Um componente tem um `selector`, que é o nome da tag que o pai usa. Um `input` é o valor que o pai passa:

```ruby
# frozen_string_literal: true

module Shop
  module Components
    # A child component: its label is an input, so the page that holds it changes the label from outside.
    class Badge < Boto::Component
      selector "shop-badge"
      input :label, String
    end
  end
end
```
{: data-file="gems/boto-rb-web/test/e2e/fixture/apps/shop/src/components/badge.rb" }

```erb
<%# in the page that uses the component %>
<shop-badge [label]="label"></shop-badge>
```

Quando o pai muda `label` no navegador, o filho re-renderiza na hora e o servidor recebe um refresh com o input novo. O filho nunca atribui ao estado do pai: ele só recebe o input.

Um filho também pode aparecer numa linha que o navegador renderizou, como um `each` que ganha um item. A tag chega vazia, sem snapshot: o runtime pede o filho ao servidor (que confere a classe pelos templates e converte os inputs), preenche a tag com o HTML do filho e o monta.

| Peça | Página | Componente | Para que serve |
|---|---|---|---|
| `get`, `post`... e `param` | sim | não | rota e params, como no endpoint |
| `layout` | sim | não | o layout de `_layouts/` |
| `request`, `principal`, `set_cookie` | sim | não | o request e os cookies do navegador |
| `selector "boto-cart"` | não | sim | o nome da tag do componente |
| `input :nome, Tipo` | não | sim | valor que o pai passa, tipado |
| `state :nome, Tipo, default:` | sim | sim | estado reativo, no navegador e no servidor |
| `computed def` | sim | sim | valor derivado, em Ruby |
| `action def` | sim | sim | o que roda no servidor |
| `arg :nome, Tipo` | sim | sim | tipo de um argumento da ação logo abaixo |
| `emit :evento, **dados` | não | sim | avisa um evento ao pai |
| `def mount` / `def refresh` | sim | sim | carga inicial (e a recarga) no servidor |
| `subscribe { "canal" }` | sim | sim | atualizações ao vivo |

## Estado, ações e computed

```ruby
# frozen_string_literal: true

module Shop
  module Components
    # The cart: states and a computed that also run in the browser, and actions that run on the server.
    class Cart < Boto::Component
      selector "shop-cart"

      CATALOG = [
        Catalog::Item.new(1, "Café", BigDecimal("12.50")),
        Catalog::Item.new(2, "Pão de queijo", BigDecimal("4.00")),
        Catalog::Item.new(3, "Suco", BigDecimal("7.90"))
      ].freeze
      COUPONS = { "BLACK10" => BigDecimal("10") }.freeze

      state :items, [Catalog::Item], default: []
      state :coupon, String, required: false
      state :discount, BigDecimal, default: 0
      state :error, String, required: false

      computed def total = items.sum(&:price) - discount

      arg :id, Integer
      action def add(id:)
        item = CATALOG.find { _1.id == id } or return
        return if items.any? { _1.id == id }

        self.items = items + [item]
      end

      arg :index, Integer
      action def remove(index:)
        self.items = items.reject.with_index { |_item, position| position == index }
      end

      action def apply_coupon
        amount = COUPONS[coupon.to_s.strip]
        self.discount = amount || 0
        self.error = amount ? nil : "Cupom inválido"
      end
    end
  end
end
```
{: data-file="gems/boto-rb-web/test/e2e/fixture/apps/shop/src/components/cart.rb" }

- **`state`:** o valor vive no navegador e vai ao servidor junto com cada ação. Um valor que o navegador mudou chega à ação como entrada não confiável, já coagido pelo tipo. Os tipos são os do `Boto::Schema`, com as mesmas opções (`required:`, `max:`, `min:`...).
- **`readonly: true`:** marca o que só o servidor muda. O navegador não consegue alterá-lo, e a assinatura do snapshot confere isso.
- **`action def`:** só os métodos marcados com `action` são chamáveis pelo navegador. A resposta traz só os estados que mudaram e os eventos emitidos.
- **`arg`:** cada keyword da ação declara o tipo numa linha `arg` logo acima, como o `param` acima do `call`. Um valor inválido dá `422` antes de a ação rodar.
- **`computed def`:** um método normal, lido no template como valor. Se o corpo cabe no subconjunto que vira JavaScript (veja a próxima seção), é recalculado no navegador. Se não cabe, roda no servidor.

## O template

O template é ERB, com as mesmas regras de escape: `<%= %>` escapa, e os blocos `if`, `each` e `each_with_index` são Ruby. Os atributos com `(`, `[` e `hook` ganham o comportamento do runtime:

| O quê | Sintaxe | Exemplo |
|---|---|---|
| Evento | `(evento)` | `(click)="bump(by: 1)"` |
| Modificadores | `.prevent`, `.stop`, `.enter`, `.esc`, `.debounce` ou `.debounce.N` (ms) | `(input.debounce.300)="save"` |
| Dado do evento | `event` | `(input)="query = event.value"` |
| Propriedade | `[prop]` | `[disabled]="items.empty?"` |
| Classe, estilo, atributo | `[class.x]`, `[style.x]`, `[attr.x]` | `[class.active]="tab == 'a'"` |
| Várias classes | `[class]` com Hash | `[class]="{ 'w-1/2' => open }"` |
| Duas vias | `[(model)]` | `<input [(model)]="coupon">` |
| Item de lista | `[track]` | `<li [track]="item.id">` |
| Componente filho | a tag do `selector` | `<shop-badge [label]="label">` |
| Carregando | `pending?(:ação)` | `[disabled]="pending?(:apply_coupon)"` |
| Biblioteca de JS | `hook="nome"` | `<div hook="tally">` |

Um exemplo real, da fixture `shop`:

```erb
<input data-test="coupon" [(model)]="coupon" placeholder="Cupom">
<button data-test="apply-coupon" (click)="apply_coupon" [disabled]="pending?(:apply_coupon)">Aplicar</button>
```

Regras do template:

- **Um comando por evento:** `(evento)` aceita uma ação ou uma atribuição a um estado. Dois comandos separados por `;` são recusados no boot; mais de um passo vira uma `action def`.
- **Uma troca por vez:** as ações, os refreshes e os blocos do servidor de um componente vão um depois do outro, cada um com o snapshot que a resposta anterior trouxe; dois cliques rápidos não partem do mesmo estado. Um clique ou submit dado antes de o módulo do componente carregar roda quando ele monta.
- **Quem muda o quê:** à esquerda de `=`, o nome é sempre um estado do dono do template. O pai nunca atribui ao estado do filho: passa um `[input]`.
- **`emit`:** o filho avisa o pai com um evento, e o pai reage com `(evento)`. Com `**event`, os dados do evento seguem como estão, e a ação do pai os trata como entrada não confiável:

```ruby
# src/components/product_card.rb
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
<boto-product-card [track]="product.id" [product]="product"
                   (added)="add_to_cart(**event)"></boto-product-card>
```

### O que reage no navegador

O compilador lê o template e o corpo dos `computed def` e decide, bloco a bloco, pelo tipo de cada expressão. O que ele consegue tipar do começo ao fim vai para o navegador; o resto fica no servidor.

- **No navegador:** estados, inputs, params e campos declarados nos schemas (`item.name`); literais, comparações, `&&`, `||`, `!`, aritmética, ternário e interpolação; `nil?`, `empty?`, `any?`, `all?`, `none?`, `size`, `length`, `count`, `first`, `last`, `sum`, `map`, `select`/`filter`, `reject`, `find` e `sort_by`; `strip`, `upcase`, `downcase`, `start_with?`, `end_with?` e `to_s`; decimais com `+`, `-`, `*` e comparações (sem `/`); e os helpers de cliente.
- **No servidor:** constantes (repositories, operations), métodos fora da lista e qualquer expressão de tipo desconhecido. O bloco fica no servidor: quando um estado que ele lê muda, o navegador pede o render só desse bloco.

Nada quebra fora do subconjunto; só passa a existir um request no meio. O `boto check` lista cada leitura que cai no servidor, com arquivo e linha.

## Helpers

Os helpers de série valem nos dois lados: `currency`, `number`, `date`, `time`, `pluralize` e `truncate`. O projeto cria os seus em `src/helpers/`, com `extend Boto::Helper`:

```ruby
# frozen_string_literal: true

module Painel::Helpers::Money
  extend Boto::Helper

  client def brl(value) = "R$ #{number(value, precision: 2)}"
  def status_label(order) = "Status: #{order.status}"
end
```
{: data-file="apps/painel/src/helpers/money.rb" }

- Todo módulo de `src/helpers/` entra sozinho nos templates das views e dos componentes do projeto. Os helpers de outro projeto não entram.
- `client def` marca um helper que também roda no navegador. O corpo precisa caber no subconjunto; o `boto check` acusa o que não cabe.
- Sem `client`, o helper roda só no servidor, e o bloco que o usa também.
- Um nome repetido, ou igual ao de um helper de série, é recusado no boot.

## Layouts e `boto_head`

```erb
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title><%= title %></title>
<%== boto_head %>
</head>
<body>
<%== yield %>
</body>
</html>
```
{: data-file="apps/painel/src/views/_layouts/application.html.erb" }

- `boto_head` escreve o CSS do runtime, o CSS do projeto (`application.css`), a `<meta name="csrf-token">` quando o projeto tem `:csrf`, e o script de boot. Sem ele no `<head>`, a página não liga o runtime.
- `yield` é o template da página ou do componente. Use `<%==` para `boto_head` e `yield`, porque o HTML deles já vem pronto.

## Animações e listas

- **Entrada e saída:** `animate.enter="classe"` e `animate.leave="classe"`. O valor é uma lista de classes, então serve uma animação pronta ou classes do Tailwind. O runtime espera a transição acabar antes de remover o elemento, inclusive quando quem o tira é o servidor.
- **Prontas:** `fade-in`, `fade-out`, `slide-in`, `slide-out`, `scale-in`, `scale-out` e `shake`, no CSS que vem com a gem.
- **Listas:** com `[track]`, inserir, remover e reordenar animam sozinhos (FLIP).

```erb
<ul data-test="cart-items">
  <% items.each_with_index do |item, i| %>
    <li [track]="item.id" animate.enter="fade-in" animate.leave="fade-out" data-test="cart-item">
      <%= item.name %> - <%= currency(item.price) %>
      <button data-test="remove-item" (click)="remove(index: i)">Remover</button>
    </li>
  <% end %>
</ul>
```
{: data-file="gems/boto-rb-web/test/e2e/fixture/apps/shop/src/views/_components/cart.html.erb" }

### Hooks de JavaScript

Para uma biblioteca de JavaScript, o elemento leva `hook="nome"` e o módulo fica em `src/assets/hooks/nome.js`. O módulo exporta `mounted`, `updated` e `removed`, cada um recebendo o elemento. O morph não mexe dentro desse elemento.

```js
// src/assets/hooks/tally.js
export function mounted(el) { /* attach the library to el */ }
export function updated(el) { /* el was redrawn by the morph */ }
```

O nome do hook aceita só letras minúsculas, números, `_` e `-`.

## Estilos

- **Estilo com escopo:** um `.css` ao lado de uma view ou de um componente (`cart.css` junto de `cart.html.erb`) vale só para ele. O compilador acrescenta um atributo de escopo ao HTML e aos seletores.
- **Estilo global:** `src/assets/application.css`, carregado pelo `boto_head`.

## Tailwind

Com `--css tailwind`, o `application.css` começa com:

```css
@import "tailwindcss";
@source "../views";
@source "../helpers";
```
{: data-file="apps/painel/src/assets/application.css" }

- **Classes escritas por extenso:** o scanner do Tailwind só acha as classes escritas inteiras no template (`class`, `[class.x]`, as chaves de `[class]` e `animate.enter`). Uma classe montada por interpolação, como `"bg-<%= cor %>-500"`, não é encontrada. O `boto check` avisa quando vê uma.
- **O CSS compilado** sai pela gem `tailwindcss-ruby` e, fora de `development`, sai minificado.

## Navegação

Um `<a href>` para uma view do mesmo projeto troca de página sem recarregar: o runtime busca o HTML, troca o `<body>` e atualiza o histórico. Para forçar a navegação comum, use `data-reload` no link. Links com `download` também seguem o caminho normal.

## Ao vivo

Uma página se inscreve num canal com `subscribe`, e uma operation publica nele com `publish` (o plugin `:pubsub` precisa estar em `config/plugins.rb`):

```ruby
# frozen_string_literal: true

module Shop
  module Orders
    # The list follows the "orders" channel: each message makes the page run mount again.
    class Index < Boto::PageEndpoint
      get "/orders"

      state :orders, [Shop::Orders::Order], default: [], readonly: true

      subscribe { "orders" }

      def mount
        self.orders = Shop::Orders::Store.shared.all
      end
    end
  end
end
```
{: data-file="gems/boto-rb-web/test/e2e/fixture/apps/shop/src/endpoints/orders/index.rb" }

```ruby
# After changing the orders, the operation signals the channel
publish("orders", :changed, nil)
```

- **O evento só avisa:** a mensagem não entra no estado. Ao chegar, o servidor roda o `mount` de novo com os params assinados e devolve só os estados que mudaram. Um componente com `subscribe` faz o mesmo com o próprio `refresh`.
- **`def refresh`:** substitui o `mount` na recarga, quando a carga inicial é pesada e a atualização pode ser menor.
- **Estados que o `mount` não atribui** (um menu aberto, o texto que o usuário digita) continuam como estão.
- **Sem `:pubsub`:** a página nunca recebe nada; o `boto check` avisa.

## Telemetria

Com `plugin.use :telemetry` no `config/plugins.rb` (e a gem `boto-rb-telemetry` no Gemfile do projeto), o monitor do management-ui mostra uma linha por página e uma por ação (`POST /_boto/web/components/buy_button#buy`), e a aba Serviços lista as páginas com o selo `page`. O template não liga o plugin. Veja [Telemetria]({{ '/guide/telemetry/' | relative_url }}).

## Testes

Views e componentes são testados em Ruby, sem navegador. `build` monta o componente com os inputs e roda o `mount`; as ações são métodos comuns e podem ser chamadas direto:

```ruby
cart = Shop::Components::Cart.build
cart.add(id: 1)
assert_equal 1, cart.items.size
```

`Boto::Component.render` devolve o HTML do template, como a página o renderiza, sem app nem servidor (os snapshots dos filhos são assinados com uma chave descartável):

```ruby
page = Painel::Home::Index.build
page.bump(by: 2)
assert_includes Boto::Component.render(page), "Count: 2"
```

Uma página que lê o request recebe um com `env:`; sem ele, o request vem vazio:

```ruby
env = Rack::MockRequest.env_for("/preferences", "HTTP_COOKIE" => "currency=USD")
page = Shop::Preferences::Show.build(env:)
assert_equal "USD", page.currency
```

Uma página é testada pela pilha Rack, como o template gera:

```ruby
# frozen_string_literal: true

require "test_helper"

class PainelHomeTest < Minitest::Test
  def test_home_renders_the_counter_at_zero
    response = Rack::MockRequest.new(APP).get("/", "HTTP_HOST" => "example.org")

    assert_equal 200, response.status
    assert_includes response.body, "Count: 0"
    assert_includes response.body, "<!DOCTYPE html>"
  end
end
```
{: data-file="apps/painel/test/endpoints/home/index_test.rb" }

O `boto g view` gera o teste com um `flunk` de propósito: ele falha até você escrever a asserção. `--skip-tests` não gera o arquivo.

## Gerando views e componentes

```bash
boto g view painel orders/show        # infers GET /orders/:id from the action
boto g view painel orders/create      # infers POST /orders
boto g component painel cart          # src/components/cart.rb, src/views/_components/cart.html.erb and the test
```

Os geradores só funcionam em projetos `web`. `boto g view` grava a página em `endpoints/` e o template em `views/`; `boto g endpoint` continua gravando um endpoint JSON, também num projeto web. O componente sai com a tag `boto-cart`, no formato do `selector`.

## Segurança

- **Snapshot assinado:** cada página e cada resposta de ação leva um snapshot assinado com HMAC-SHA256. Ele guarda a classe, os params, os estados `readonly` e o caminho dos componentes. Um snapshot adulterado dá `400` e nada roda.
- **Validade:** o snapshot vence em 12 horas por padrão. Cada resposta traz um snapshot novo, então uma página em uso não vence. Um snapshot vencido dá `400` com o motivo `expired`: o runtime busca a página de novo e repete a ação uma vez. Se falhar de novo, o erro aparece como o de qualquer ação. O prazo é configurável em `app.web snapshot_ttl:` (veja [Configuração]({{ '/reference/configuration/' | relative_url }})).
- **Chave:** a chave vem de `BOTO_SECRET_KEY` (veja [Variáveis de ambiente]({{ '/reference/environment/' | relative_url }})). Fora de `development`, o projeto não sobe sem ela, e o `boto deploy` recusa um projeto web sem a chave. Em `development`, o `boto run` gera uma e grava no `.env.development.local` do projeto, que fica fora do git, para que reiniciar o servidor não invalide as páginas abertas. Cada uso (snapshot, sessões) tem a sua subchave, derivada com HKDF.
- **Estado é visível:** ele vai ao navegador. Nunca guarde segredo num `state`. O `boto check` avisa sobre estados com nomes como `password`, `token` e `secret`.
- **Sessão num state:** o que uma página copia de `request.session` ou de um cookie `http_only` para um `state` fica visível no navegador. Guarde em `request.session`, que é criptografada.
- **Entrada do navegador:** estados mudados pelo cliente, argumentos de ação (`arg`) e inputs de filho são coagidos pelos tipos, com `422` quando inválidos. `readonly` só muda pelo servidor, e só `action def` é chamável.
- **Plugins:** `:sessions` guarda a sessão num cookie assinado e criptografado, `:csrf` exige o token em cada ação e `:secure_headers` põe os cabeçalhos de segurança. Os três estão em [Plugins]({{ '/reference/plugins/' | relative_url }}). O `:csrf` vale para as ações da view, que passam pela mesma pilha dela.

## Avisos do `boto check`

O `boto check` aponta, sem falhar, estes casos:

- uma página sem rota;
- um template em `views/` que nenhuma página renderiza;
- uma leitura que cai no servidor, com arquivo e linha;
- um `client def` fora do subconjunto;
- uma classe de Tailwind montada por interpolação;
- um estado com nome de segredo;
- uma página que usa `subscribe` num projeto sem `:pubsub`.
