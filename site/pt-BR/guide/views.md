---
title: Views e componentes
parent: Guia
lang: pt-BR
permalink: /guide/views/
nav_order: 17
---

# Views e componentes

Uma página é um endpoint mais uma view. O endpoint é um `Boto::Endpoint` em `endpoints/`, do mesmo tipo de um endpoint JSON: tem a rota, os params e os dados que a página mostra. A view é um `Boto::View` em `views/`, ao lado do template: ela monta o que o endpoint devolve, guarda o estado reativo e roda as ações no servidor. O que o template consegue ler no navegador vira JavaScript e reage sem request; o resto roda no servidor.

Componentes são pedaços de tela reutilizáveis. Eles têm o mesmo estado reativo e as mesmas ações, mas não têm rota: recebem dados por props ou de um endpoint próprio (`source`). Esta página cobre a pasta de um projeto web, o endpoint e a view de uma página, os componentes e seus quatro papéis, os objetos do navegador (stores, cookies, `browser` e `event`), a regra que mantém a view longe do código de negócio, o template, os helpers, as animações, os estilos, o ao vivo, os testes e a segurança.

O [exemplo store](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/store) tem um projeto web `storefront`: uma página de produtos com um botão de compra que faz o pedido sem recarregar a página. O [exemplo kitchen](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/kitchen) é uma solution inteira neste template: a página de pedido do garçom e o quadro da cozinha, que se atualizam ao vivo, com componentes no layout.

## Criando um projeto web

```bash
boto add web painel
boto add web painel --css tailwind
```

O template `web` gera uma página `home` com um contador: o endpoint `home`, a view `home` com o template, um layout e os plugins de segurança em `config/plugins.rb`. `--css tailwind` adiciona a gem `tailwindcss-ruby` e um `application.css` com `@import "tailwindcss"`. Sem a opção, o CSS é o global e simples.

## A cadeia: endpoint, view e template

Uma página lê os dados pelo seu endpoint, e por mais nada:

```text
view (views/)                ---call_endpoint, reload--->  endpoint (endpoints/)
component (components/)      ---source, call_endpoint--->  endpoint (endpoints/)
endpoint (endpoints/)        ---operation (escritas)---->  operation (operations/)  <--> repository <--> banco
operation                    ---publish----------------->  subscribe: a view roda o endpoint dela de novo
```

- **A view só vê o que o endpoint devolve.** O `call` do endpoint devolve os dados, já serializados pelo `returns`, e o `mount` da view recebe esse valor. A view nunca tem uma operation, um repository ou um model.
- **O endpoint pode ler o repository direto.** Um `GET` que só lista dados não precisa de operation. Regra de negócio e escrita passam por uma operation.
- **Uma página, um endpoint.** Uma página com dados de várias fontes não junta endpoints na view: o endpoint dela chama as operations e devolve tudo junto, num request só. Dentro de um endpoint, `concurrently` roda as chamadas independentes em paralelo.
- **Dados comuns a todas as páginas** (o usuário logado no layout) vêm de um componente com endpoint próprio (`source`), e não repetidos no retorno de cada página.
- **Tempo real:** um `publish` só avisa a view. O dado não vai junto com o aviso: a view roda o endpoint dela de novo, com o `:auth` e o `authorize` dele.

Cada camada é conferida no boot e pelo `boto check`. Veja [A regra é conferida](#a-regra-é-conferida).

## Pastas e namespaces

```
apps/painel/src/
├── endpoints/
│   ├── orders/
│   │   └── index.rb            # Painel::Orders::Index, o endpoint da página (Boto::Endpoint)
│   └── home/
│       └── index.rb
├── views/
│   ├── orders/
│   │   ├── index.rb            # Painel::Views::Orders::Index, a view (Boto::View)
│   │   ├── index.html.erb      # o template da página
│   │   └── index.css           # opcional: estilo só desta página
│   ├── home/
│   │   ├── index.rb
│   │   └── index.html.erb
│   ├── _components/
│   │   ├── cart.html.erb       # o template do componente
│   │   └── cart.css            # opcional: estilo só deste componente
│   └── _layouts/
│       └── application.html.erb
├── components/
│   └── cart.rb                 # Painel::Components::Cart
├── helpers/                    # módulos com extend Boto::Helper
└── assets/
    ├── application.css         # CSS global
    └── hooks/                  # módulos JavaScript (veja Animações)
```

- Cada página são dois arquivos com o mesmo caminho em duas pastas. `endpoints/orders/index.rb` é o endpoint (`Painel::Orders::Index`), e `views/orders/index.rb` é a view (`Painel::Views::Orders::Index`). O template é `views/orders/index.html.erb`, e o `.css` com escopo fica ao lado dele.
- O boot recusa uma view sem o endpoint dela, uma view sem o template e uma view numa pasta de versão (`endpoints/vN/`): o endpoint é quem espelha a view, e é ele quem tem a rota.
- Os componentes ficam em `components/`, sob `Painel::Components`, e o template e o estilo ficam em `views/_components/`. Um componente nunca vira página e nunca tem rota.
- A pasta `_layouts/` guarda os layouts.
- Um componente e uma pasta de página com o mesmo nome não colidem: cada um tem o próprio namespace.

## O endpoint de uma página

O endpoint é um endpoint comum: rota, params, `returns` e `call`. A página `home` do template `web`:

```ruby
# frozen_string_literal: true

class Painel::Home::Index < Boto::Endpoint
  get "/"
  returns Painel::CounterSchema

  def call = { count: 0 }
end
```
{: data-file="apps/painel/src/endpoints/home/index.rb" }

A página também lê o request, como um endpoint faz. A moeda é um cookie que o endpoint declara, e a view a grava na ação (veja a próxima seção):

```ruby
# frozen_string_literal: true

module Shop
  module Preferences
    # The currency is a cookie the page writes from its view: the choice comes back on the next visit.
    class Show < Boto::Endpoint
      get "/preferences"
      cookie :currency
      returns CurrencySchema

      def call = { currency: get_cookie(:currency) || "BRL" }
    end
  end
end
```
{: data-file="gems/boto-rb-web/test/e2e/fixture/apps/shop/src/endpoints/preferences/show.rb" }

- **`principal` e `authorize`:** o endpoint os tem como qualquer endpoint. A view não tem `principal`: quem é o usuário e o que ele pode ver vêm no retorno do endpoint.
- **Cookies:** `cookie :nome` declara um cookie que o endpoint lê, e `get_cookie` o lê. As opções dos cookies gravados pelo endpoint (`sets_cookie` e `set_cookie`) são as de [cookies do endpoint]({{ '/guide/endpoints/' | relative_url }}).
- **Erros:** um `not_found`, um `unauthorized` ou qualquer erro do endpoint no GET mostra a página de erro, e a view não roda.

## A view

A view monta o retorno do endpoint e guarda o estado da página. A view `home` do template `web`:

```ruby
# frozen_string_literal: true

# Mounts the home endpoint's return into state, and changes the count on the server when the browser clicks.
class Painel::Views::Home::Index < Boto::View
  state :count, Integer, default: 0

  def mount(value)
    self.count = value[:count]
  end

  arg :by, Integer
  action def bump(by:)
    self.count = count + by
  end
end
```
{: data-file="apps/painel/src/views/home/index.rb" }

```erb
<h1>Counter</h1>
<p>Count: <%= count %></p>
<button (click)="bump(by: 1)">Add one</button>
```
{: data-file="apps/painel/src/views/home/index.html.erb" }

- **`mount(value)`:** roda no servidor na primeira renderização e a cada `reload`, com o valor que o `call` do endpoint devolveu, serializado pelo `returns`: um Hash ou um Array de Hashes, com chaves Symbol, nunca o objeto do model.
- **Rota e params:** a view não tem rota própria. A rota e os params são os do endpoint, e os params da view também são os do endpoint.
- **`title`:** uma view pode definir o método `title`, que vai para o `<title>` do layout. Sem ele, o título é o nome do projeto.
- **`layout`:** `layout :nome` escolhe o layout de `_layouts/` (o padrão é `application`); `layout false` renderiza sem layout.
- **`call_endpoint` no `mount` é recusado:** o dado vem do endpoint da view, pelo `mount`.

### Ações

Uma ação muda o estado ou chama endpoints. Ela não alcança operations nem repositories:

```ruby
# frozen_string_literal: true

module ShopProject
  module Views
    module Products
      # Fixture: mounts the endpoint's list, rendered by index.html.erb. Its buy action calls the cart endpoint: the
      # product it added, or the messages of its 422.
      class Index < Boto::View
        state :products, [ProductSchema], default: []
        state :added, ProductSchema, required: false
        state :messages, [String], default: []
        state :clicked, String, required: false

        def mount(products)
          self.products = products
        end

        arg :id, Integer
        action def buy(id:)
          self.added = call_endpoint(ShopProject::Cart::Add, product_id: id)
          self.messages = []
        rescue Boto::View::EndpointError => error
          self.messages = error.messages
        end

        arg :path, String
        action def visit(path:) = browser.navigate(path)

        action def note(event) = self.clicked = event.target.id
      end
    end
  end
end
```
{: data-file="gems/boto-rb-web/test/support/shop/src/views/products/index.rb" }

- **`call_endpoint(Endpoint, **params)`:** roda um endpoint do mesmo projeto, no mesmo processo, com os plugins do endpoint (`:auth`, `authorize`, `rate_limit`) e o principal do request, e devolve o retorno serializado. O endpoint precisa ser do app: uma classe que não é um endpoint dele é recusada. Um endpoint com `events` (SSE) também é recusado. Qualquer verbo pode ser chamado, porque a ação altera dados.
- **`Boto::View::EndpointError`:** um erro do endpoint (um 422, um 403, um 404) chega à ação como essa exceção, com `status` e `messages`. A ação mostra as mensagens no estado e a página continua na tela. No exemplo, o 422 do carrinho vai para `messages`.
- **`reload`:** roda de novo o endpoint da página, com os params que ela tem, e monta o retorno novo. Uma ação que altera dados e precisa mostrar a lista nova chama `reload` depois do `call_endpoint`.
- **`refresh`:** o mesmo que `reload` numa view.
- **`browser`:** os comandos da ação rodam no navegador, depois dos estados da resposta (veja a seção de objetos do navegador).

## Componentes

Um componente tem um `selector`, que é o nome da tag que o pai usa. Uma `prop` é o valor que o pai passa:

```ruby
# frozen_string_literal: true

module Shop
  module Components
    # A child component: its label is an input, so the page that holds it changes the label from outside.
    class Badge < Boto::Component
      selector "shop-badge"
      prop :label, String
    end
  end
end
```
{: data-file="gems/boto-rb-web/test/e2e/fixture/apps/shop/src/components/badge.rb" }

```erb
<%# in the page that uses the component %>
<shop-badge [label]="label"></shop-badge>
```

Quando o pai muda `label` no navegador, o filho renderiza de novo na hora e o servidor recebe um refresh com a prop nova. O filho nunca atribui ao estado do pai: ele só recebe a prop.

- **Default:** `prop :tone, String, default: "neutral"` é o valor quando a tag não passa a prop. Sem `default:`, é `nil`.
- **Literal ou expressão:** `tone="warning"` passa o texto, coagido pelo tipo da prop; `[tone]="order.tone"` passa uma expressão do pai. Um literal que o tipo recusa para o boot, com o arquivo e a linha.
- **Só as props chegam:** o componente desenha os próprios elementos, então um atributo que não é prop (`class`, `aria-label`) não chega a nenhum deles. O `boto check` avisa com o arquivo e a linha.

Um filho também pode aparecer numa linha que o navegador renderizou, como um `each` que ganhou mais um item. A tag chega vazia, sem snapshot: o runtime pede ao servidor (o servidor confere a classe com os templates e coage as props), preenche a tag com o HTML do filho e o monta.

| Peça | View | Componente | Para que serve |
|---|---|---|---|
| `get`, `post`... e `param` | não (são do endpoint) | não | rota e params, no endpoint |
| `layout` | sim | não | o layout de `_layouts/` |
| `cookies`, `set_cookie`, `delete_cookie` | sim | sim | os cookies do navegador (veja abaixo) |
| `selector "boto-cart"` | não | sim | o nome da tag do componente |
| `prop :nome, Tipo` | não | sim | valor que o pai passa, tipado |
| `source Endpoint, param: :prop` | não (o endpoint é o espelho) | sim | dados de um endpoint próprio |
| `state :nome, Tipo, default:` | sim | sim | estado reativo, no navegador e no servidor |
| `computed def` | sim | sim | valor derivado, em Ruby |
| `action def` | sim | sim | o que roda no servidor |
| `arg :nome, Tipo` | sim | sim | tipo de um argumento da ação logo abaixo |
| `call_endpoint`, `reload` | sim | sim | chama um endpoint; a view recarrega a dela |
| `emit :evento, **dados` | não | sim | avisa o pai que um evento aconteceu |
| `mount(value)` | sim, com o retorno do endpoint | sim, com o retorno do source (se tiver) | carga inicial no servidor |
| `subscribe { "canal" }` | sim | sim | atualizações ao vivo |

`prop` se chamava `input` até a 2.4. O `input` continua funcionando como alias depreciado: o boot avisa uma vez por classe em development e test, o `boto check` lista cada declaração, e ele sai na 4.0.

### Os quatro papéis de um componente

Um componente tem um dos quatro papéis, e a regra é a mesma em todos: dado do servidor chega a um componente só por um endpoint.

1. **Só apresentação.** Ele recebe `prop`s e desenha, sem endpoint e sem ação. A maioria dos componentes é assim: o `shop-badge` acima.
2. **Estado local e ações que gravam.** O texto que o usuário digita é o estado do componente, e não vai a lugar nenhum até ser enviado. A ação chama `call_endpoint` com o endpoint que grava os dados, e assim valem o `:auth`, o `authorize` e o schema dele. Um `422` volta como `Boto::View::EndpointError`, e o componente mostra as mensagens sem sair da tela. No sucesso, ele avisa o pai com `emit`. O componente conhece só o endpoint, não as operations por trás dele. O `call_endpoint` de um componente é o mesmo que aparece no exemplo de ações da view, acima.
3. **Dados próprios, iguais em toda página: `source`.** O usuário logado no layout é o exemplo. O componente declara um endpoint sem params, e o `mount` recebe o retorno. Na página, o servidor roda o endpoint da página e o `source` do componente em sequência, cada um com o seu `:auth` e o seu `authorize`:

   ```ruby
   # frozen_string_literal: true

   module ShopProject
     module Components
       # Fixture: the shopper, from an endpoint of its own (no input), mounted in every page that renders it.
       class CurrentUser < Boto::Component
         selector "boto-current-user"
         source ShopProject::Me::Show
         state :me, MeSchema, required: false

         def mount(me)
           self.me = me
         end
       end
     end
   end
   ```
   {: data-file="gems/boto-rb-web/test/support/shop/src/components/current_user.rb" }

4. **Dados próprios que dependem de uma prop, e atualizações ao vivo: `source` com params e `subscribe`.** O `source` tira os params das props do componente (`id: :product_id` liga o `id` do endpoint à prop `product_id`). Um `subscribe` no mesmo componente roda o `source` de novo quando o canal avisa. O evento não leva dados: ele só avisa.

   ```ruby
   # frozen_string_literal: true

   module ShopProject
     module Components
       # Fixture: the stock of the product its input names; the source takes the input as the endpoint's id. It
       # subscribes to the product's stock channel, so a page that renders it streams its changes.
       class StockBadge < Boto::Component
         selector "boto-stock-badge"
         prop :product_id, Integer
         source ShopProject::Products::Stock, id: :product_id
         state :stock, StockSchema, required: false

         subscribe { "stock:#{product_id}" }

         def mount(stock)
           self.stock = stock
         end
       end
     end
   end
   ```
   {: data-file="gems/boto-rb-web/test/support/shop/src/components/stock_badge.rb" }

- **`emit`:** o componente avisa o pai que um evento aconteceu: `emit :nome, **dados`. Os dados são coletados na resposta, e o pai reage com `(nome)` no template.

### O que o `source` (e o `call_endpoint`) aceita

O boot confere um `source` e cita a classe e o endpoint na mensagem:

1. **Só endpoints do mesmo projeto.** O endpoint roda com os plugins, o `:auth` e a configuração do projeto dele. Um source que não é endpoint do app é recusado (`is not an endpoint of this app`). Para mostrar dados de um projeto referenciado, o endpoint do próprio projeto chama a operation da ref:

   ```ruby
   # apps/storefront/src/endpoints/products/index.rb (storefront refs sales)
   class Storefront::Products::Index < Boto::Endpoint
     get "/products"
     returns [Sales::ProductSchema]

     def call = Sales::Products::List.call.value!
   end
   ```
   Vale também para o `call_endpoint`.
2. **Só leitura: `get` ou `query`.** O `source` roda na montagem e a cada aviso do `subscribe`, sem o usuário pedir; um `post` gravaria a cada recarga. Alterar dados é papel do `call_endpoint`, numa ação, que aceita qualquer verbo.
3. **Com `returns`.** O `mount` recebe o retorno serializado pelo schema; sem contrato, o boot recusa.
4. **Todos os params obrigatórios mapeados.** Em `source ShopProject::Products::Stock, id: :product_id`, cada param obrigatório do endpoint vem de uma `prop` do componente, ou de um valor fixo. Param faltando, ou prop que o componente não declara, para o boot com os dois nomes.
5. **Nada de stream.** Um endpoint com `events` (SSE) não serve de `source`. A atualização ao vivo de um componente é o `subscribe`, que roda o `source` de novo.

O mesmo endpoint pode ser o `source` de um componente e um endpoint da API pública (o `Me::Show` do fixture atende os dois). Ele roda com os plugins de endpoint (`:auth`, `authorize`, `rate_limit`) e com o principal do request. Um 403 ou um 404 do `source` na montagem vira a página de erro; num aviso do `subscribe`, o componente mantém o último estado e o erro vai para o log.

Um endpoint com [`redirects`]({{ '/guide/endpoints/' | relative_url }}#redirect) volta ao `call_endpoint` como um `Boto::Endpoint::Redirect` (`location`, `status`), sem ser seguido. A ação decide o que fazer, por exemplo navegar:

```ruby
action def checkout
  receipt = call_endpoint(ShopProject::Checkout::Start)
  browser.navigate(receipt.location)
end
```
{: data-file="gems/boto-rb-web/test/support/shop/src/views/products/index.rb" }

### Objetos do navegador

Uma view e um componente podem guardar estado no navegador e ler dados do navegador. Os dois rodam no servidor, e o código que o compilador leva ao navegador segue as mesmas regras.

**Estado guardado no navegador.** Um `state` com `store:` sobrevive a recarregar a página, sem endpoint nenhum:

```ruby
# frozen_string_literal: true

# Fixture: a component with a state in each browser store and one in a cookie, for the module's stores export.
class ModuleStoresSidebar < Boto::Component
  selector "module-stores-sidebar"
  state :open, Boto::Boolean, default: true, store: :local
  state :filter, String, default: "", store: :session
  state :theme, String, default: "light", store: :cookie
  state :count, Integer, default: 0
end
```
{: data-file="gems/boto-rb-web/test/support/templates/module_stores_sidebar.rb" }

- **`store: :local` e `store: :session`:** o servidor renderiza com o `default`. No mount, o runtime lê o valor salvo no `localStorage` ou no `sessionStorage`, aplica e o manda nas ações seguintes, como um `[(model)]`. Toda mudança do state é gravada de volta. A chave é `boto:<classe>:<state>`, por exemplo `boto:ModuleStoresSidebar:open`.
- **`store: :cookie`:** o servidor lê o cookie no GET e já renderiza com ele, para a página nunca piscar o tema errado. O tipo precisa ser `String`, `Integer`, `Float` ou `Boolean`. O cookie se chama `boto_<classe em snake case>_<state>`, ou o nome dado com `cookie:` (`cookie: :kitchen_theme`), para um layout ler; é gravado pelo navegador, então não é `HttpOnly`: `path=/`, `SameSite=Lax`, `Secure` em HTTPS e um ano de validade. O servidor o grava com os mesmos atributos quando uma ação muda o state.
- **Valor vindo do navegador é entrada não confiável:** passa pelo tipo do `state` (e `min:`, `max:`, `values:`); um valor que não converte volta ao `default`, sem erro.

**Cookies.** `cookies[:nome]` lê um cookie. No servidor, lê os cookies do request; no navegador, os que não são `HttpOnly`. `set_cookie` e `delete_cookie` numa ação gravam na resposta, com os padrões dos cookies do endpoint (`http_only: true`, `same_site: :lax` e `secure` fora de development). O cookie do `:sessions` é recusado, como num endpoint:

```ruby
# frozen_string_literal: true

module Shop
  module Views
    module Preferences
      # The currency comes from the endpoint's cookie; choosing one writes the cookie from the view's action.
      class Show < Boto::View
        state :currency, String

        def mount(preferences)
          self.currency = preferences[:currency]
        end

        arg :code, String
        action def choose(code:)
          set_cookie "currency", code
          self.currency = code
        end
      end
    end
  end
end
```
{: data-file="gems/boto-rb-web/test/e2e/fixture/apps/shop/src/views/preferences/show.rb" }

**`browser`.** O navegador do request: onde a página está, e os comandos que a resposta da ação leva ao navegador:

| Chamada | O que faz |
|---|---|
| `browser.location` | o `path` e a `query` da página (um Hash), ou `nil` sem localização |
| `browser.language`, `browser.time_zone` | o idioma e o fuso do navegador (no GET, o idioma vem do `Accept-Language`) |
| `browser.navigate(caminho)`, `browser.replace(caminho)` | troca de página, com ou sem entrada no histórico; só caminhos do mesmo site (começam com `/`, sem `//`) |
| `browser.back` | volta no histórico |
| `browser.copy(texto)` | copia para a área de transferência |
| `browser.focus(seletor)`, `browser.scroll_to(seletor)` | foco e rolagem num elemento do template |

Só uma ação envia comandos: `navigate`, `replace`, `back`, `copy`, `focus` e `scroll_to` num `mount` ou num `refresh` levantam erro, porque ali eles só leem o navegador. Os comandos rodam no navegador depois dos estados da resposta, na ordem em que a ação os chamou. No fixture acima, `action def visit(path:) = browser.navigate(path)` é uma ação que troca de página.

**O `event` na ação.** Além dos argumentos que a tag passa, uma ação pode receber o evento que a disparou, declarando um parâmetro `event`. A tag só diz qual ação chamar; o que a ação precisa saber do clique, da tecla ou do campo vem do `event`, qualquer que seja a tag. A ação `note` da view de produtos, acima, lê o id do elemento clicado:

```ruby
action def note(event) = self.clicked = event.target.id
```

Um elemento com `data-id="3"` chega como `event.target.data[:id]`, uma String. O `event` também funciona junto com os argumentos da tag: a ação declara `event` como primeiro parâmetro posicional, e os argumentos nomeados são os da tag.

- **Como chega:** o runtime vê no módulo compilado quais ações declaram `event` e só nelas manda o evento. Uma ação sem `event` recebe o mesmo envelope de antes, sem bytes a mais.
- **O que tem:** um `Boto::View::Event` congelado, montado a partir do `Event` do DOM, só com campos serializáveis:

| Campo | De onde vem |
|---|---|
| `type` | `"click"`, `"keydown"`, `"change"`... |
| `value`, `checked` | o campo que disparou o evento |
| `key`, `ctrl`, `shift`, `alt`, `meta` | o teclado (e as teclas modificadoras num clique) |
| `x`, `y`, `button` | o mouse |
| `target.id`, `target.name`, `target.tag`, `target.data` | o elemento: id, name, tag e os `data-*` (um Hash com chaves Symbol em snake case, então `data-item-id` vira `data[:item_id]`) |

- **Entrada não confiável:** tudo no `event` vem do navegador, como Strings e booleanos. A ação converte o que usar (`Integer(...)`), e nada nele decide permissão: o endpoint chamado com `call_endpoint` confere de novo. `target.data` só traz os atributos `data-*` do próprio elemento, até um limite de tamanho (o envelope inteiro também tem limite).
- **No navegador:** a expressão `event` do template (`(input)="query = event.value"`) ganha os mesmos campos, para o subconjunto que o compilador leva ao navegador.
- **Nos testes:** `Boto::View::Event.from(...)` monta um evento a partir de um Hash com os nomes que o navegador manda. O teste chama a ação direto com ele:

  ```ruby
  event = Boto::View::Event.from("type" => "click", "target" => { "id" => "row-3", "data" => { "id" => "3" } })
  assert_equal "3", event.target.data[:id]
  ```

  Para uma API do navegador que a tabela não cobre, o caminho é um hook em `src/assets/hooks/`, como antes.

### Conteúdo na tag de um componente

Um componente cujo template tem `<%= content %>` aceita conteúdo na própria tag. O conteúdo é de quem o escreveu: os states e as ações são da página (ou do componente pai), e o filho só decide onde ele fica.

```erb
<%# a página, com state :note e action def rename %>
<boto-card [title]="'Pedido'">
  <p><%= note %></p>
  <button (click)="rename">Renomear</button>
</boto-card>

<%# o template do boto-card %>
<section class="card">
  <h2><%= title %></h2>
  <%= content %>
</section>
```

- **No servidor**, o conteúdo vai dentro do filho, onde o template dele põe o `<%= content %>`, envolto num `<boto-content>`.
- **No navegador**, o redesenho do filho mantém o conteúdo como está, e o redesenho do pai atualiza só o conteúdo. Um clique dentro dele roda a ação do pai.
- **Erros no boot:** conteúdo na tag de um componente sem `<%= content %>`, e `<%= content %>` numa view.

### `model`: um componente ligado a um state do pai

`model :value, Tipo` é um state que o pai pode ligar com `[(model)]`, como liga um `<input>`. Um componente tem no máximo um `model`.

```ruby
class Shop::Components::TextField < Boto::Component
  selector "boto-text-field"
  model :value, String
  prop :label, String
end
```

```erb
<%# a página, com state :name %>
<boto-text-field [(model)]="name" [label]="'Nome'"></boto-text-field>

<%# o template do boto-text-field %>
<label><%= label %> <input [(model)]="value"></label>
```

- **Nos dois sentidos:** o que o filho grava em `value` (digitado, ou numa ação dele) vai para o `name` da página, pelo tipo de `name`; o que a página grava em `name` chega ao `value` do filho.
- **Erros no boot:** `[(model)]` na tag de um componente sem `model`, e dois `model` na mesma classe.

## A regra é conferida

Uma view e um componente leem os dados pelo endpoint deles, nunca pelas operations, repositories ou models do projeto ou das refs.

- **`boto check` falha** com uma view ou um componente que usa uma operation, um repository, um model ou uma constante dessas pastas. A checagem lê o arquivo com o Prism e aponta o arquivo e a linha de cada uso, e a mensagem diz para ler pelo endpoint (`call_endpoint`, ou `source` num componente).
- **Em development e test,** o boot faz a mesma análise e levanta `Boto::View::LayerError` com cada uso e o caminho certo, antes de o código rodar. É uma checagem estática dos arquivos, não na chamada. Em produção ela não roda.

## O template

O template é ERB, com as mesmas regras de escape: `<%= %>` escapa, e os blocos `if`, `each` e `each_with_index` são Ruby. Os atributos com `(`, `[` e `hook` ganham o comportamento do runtime:

| O que | Sintaxe | Exemplo |
|---|---|---|
| Evento | `(evento)` | `(click)="bump(by: 1)"` |
| Modificadores | `.prevent`, `.stop`, `.enter`, `.esc`, `.debounce` ou `.debounce.N` (ms) | `(input.debounce.300)="save"` |
| Dados do evento | `event` | `(input)="query = event.value"` |
| Propriedade | `[prop]` | `[disabled]="items.empty?"` |
| Classe, estilo, atributo | `[class.x]`, `[style.x]`, `[attr.x]` | `[class.active]="tab == 'a'"` |
| Várias classes | `[class]` com um Hash | `[class]="{ 'w-1/2' => open }"` |
| Duas vias | `[(model)]` | `<input [(model)]="coupon">` |
| Item de lista | `[track]` | `<li [track]="item.id">` |
| Componente filho | a tag do `selector` | `<shop-badge [label]="label">` |
| Carregando | `pending?(:acao)` | `[disabled]="pending?(:apply_coupon)"` |
| Biblioteca JavaScript | `hook="nome"` | `<div hook="tally">` |

Um exemplo real, do fixture `shop`:

```erb
<input data-test="coupon" [(model)]="coupon" placeholder="Cupom">
<button data-test="apply-coupon" (click)="apply_coupon" [disabled]="pending?(:apply_coupon)">Aplicar</button>
```

Regras do template:

- **Um comando por evento:** `(evento)` recebe uma ação ou uma atribuição a um state. Dois comandos separados por `;` são recusados no boot; mais de um passo vira um `action def`.
- **Uma troca por vez:** as ações, refreshes e blocos do servidor de um componente seguem um após o outro, cada um com o snapshot que a resposta anterior trouxe; dois cliques rápidos não partem do mesmo estado. Um clique ou um submit feito antes de o módulo do componente carregar roda quando ele montar.
- **Quem altera o quê:** à esquerda do `=`, o nome é sempre um state do dono do template. O pai nunca atribui ao state do filho: ele passa uma `[prop]`.
- **`emit`:** o filho avisa o pai com um evento, e o pai reage com `(evento)`. Com `**event`, os dados do evento passam como estão, e a ação do pai os trata como entrada não confiável.

### O que reage no navegador

O compilador lê o template e o corpo dos métodos `computed def` e decide, bloco a bloco, pelo tipo de cada expressão. O que ele consegue tipar do início ao fim vai para o navegador; o resto fica no servidor.

- **No navegador:** states, props, params e os campos declarados nos schemas (`item.name`); literais, comparações, `&&`, `||`, `!`, aritmética (`/` e `%` só entre inteiros, arredondando para baixo como no Ruby), ternário e interpolação; `nil?`, `empty?`, `any?`, `all?`, `none?`, `size`, `length`, `count`, `first`, `last`, `sum`, `map`, `select`/`filter`, `reject`, `find` e `sort_by`; `strip`, `upcase`, `downcase`, `start_with?`, `end_with?` e `to_s`; decimais com `+`, `-`, `*` e comparações (sem `/`); `csrf_token`, que lê a `<meta name="csrf-token">` da página; e os helpers de cliente.
- **No servidor:** constantes (repositories, operations), métodos fora da lista e qualquer expressão de tipo desconhecido. O bloco fica no servidor: quando um state que ele lê muda, o navegador pede a renderização só desse bloco.

Nada quebra fora do subconjunto; só aparece um request no meio. `boto check` lista cada leitura que cai no servidor, com arquivo e linha.

## Helpers

Os helpers de série funcionam nos dois lados: `currency`, `number`, `date`, `time`, `pluralize` e `truncate`. O projeto cria os próprios em `src/helpers/`, com `extend Boto::Helper`:

```ruby
# frozen_string_literal: true

module Painel::Helpers::Money
  extend Boto::Helper

  client def brl(value) = "R$ #{number(value, precision: 2)}"
  def status_label(order) = "Status: #{order.status}"
end
```
{: data-file="apps/painel/src/helpers/money.rb" }

- Cada módulo de `src/helpers/` entra sozinho nos templates das views e componentes do projeto. Os helpers de outro projeto não.
- `client def` marca um helper que também roda no navegador. O corpo precisa caber no subconjunto; `boto check` avisa o que não cabe.
- Sem `client`, o helper roda só no servidor, e o bloco que o usa também.
- Um nome repetido, ou igual a um helper de série, é recusado no boot.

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

- `boto_head` escreve o CSS do runtime, o CSS do projeto (`application.css`), o `<meta name="csrf-token">` quando o projeto tem `:csrf`, e o script de boot. Sem ele no `<head>`, a página não inicia o runtime.
- `yield` é o template da página ou do componente. Use `<%==` para `boto_head` e `yield`, porque o HTML deles já vem pronto.

### Componentes no layout

O seletor de um componente num layout renderiza o componente no servidor, com o próprio snapshot, como no template de uma view. O `kitchen` põe o usuário logado e o tema no cabeçalho de todas as páginas:

```erb
<!DOCTYPE html>
<html data-theme="<%= cookies[:kitchen_theme] || "light" %>">
<head>
<meta charset="utf-8">
<title><%= title %></title>
<link rel="icon" type="image/png" href="<%= asset_path("boto-mark.png") %>">
<%== boto_head %>
</head>
<body class="bg-white text-zinc-900 dark:bg-zinc-900 dark:text-zinc-100">
<header class="flex flex-wrap items-center justify-between gap-4 border-b p-4">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="<%= asset_path("boto-logo-dark.svg") %>">
    <img src="<%= asset_path("boto-logo.svg") %>" alt="Boto" height="40" class="h-10 w-auto">
  </picture>
  <kitchen-current-user></kitchen-current-user>
  <kitchen-theme></kitchen-theme>
</header>
<%== yield %>
</body>
</html>
```
{: data-file="examples/kitchen/apps/kitchen/src/views/_layouts/application.html.erb" }


- **Inputs** são atributos literais entre aspas duplas (`title="Cozinha"`); o boot recusa ERB neles. O componente não lê o estado da view, que fica dentro do `yield`.
- **Ações, `source` e `subscribe`** passam pela pilha do endpoint espelhado da página, com o `:auth`, o `:csrf` e o `authorize` dele. Um componente cujo `source` lê um endpoint com `:auth` não pode estar no layout do login: o login usa outro layout (`layout :bare` na view).
- **`cookies[:nome]`** lê um cookie do request, e o cookie de sessão do `:sessions` é recusado. Com o `cookie:` de um state `store: :cookie`, o `<html data-theme>` já vem com o tema no HTML, e a página não pisca.
- **`csrf_token`** é o token mascarado do request, o mesmo da `<meta>`.
- **Navegação:** quando o runtime abre outra página, os componentes do layout voltam com os snapshots da página nova.

O tema grava o cookie; um hook copia o valor para o `<html>` quando o componente redesenha:

```ruby
# frozen_string_literal: true

# The light or dark theme, kept in the kitchen_theme cookie: the server reads it on the GET, so the page starts with the
# right one, and the layout sets it on <html> for the dark variant of the CSS.
class Kitchen::Components::Theme < Boto::Component
  selector "kitchen-theme"
  state :theme, String, default: "light", store: :cookie, cookie: :kitchen_theme

  action def toggle
    self.theme = theme == "dark" ? "light" : "dark"
  end
end
```
{: data-file="examples/kitchen/apps/kitchen/src/components/theme.rb" }


```erb
<button type="button" (click)="toggle" data-test="theme-toggle" class="rounded border px-3 py-1 text-sm">
  <%= theme == "dark" ? "Tema claro" : "Tema escuro" %>
</button>
<%# The hook keeps its inside, so it holds no label: only the theme, which the hook copies to <html>. %>
<span hook="theme" [attr.data-theme]="theme" hidden></span>
```
{: data-file="examples/kitchen/apps/kitchen/src/views/_components/theme.html.erb" }


```js
// Copies the theme of the theme component to <html>, where the dark variant of application.css reads it.
export function mounted(el) {
  apply(el);
}

export function updated(el) {
  apply(el);
}

function apply(el) {
  document.documentElement.dataset.theme = el.dataset.theme;
}
```
{: data-file="examples/kitchen/apps/kitchen/src/assets/hooks/theme.js" }


## Animações e listas

- **Entrar e sair:** `animate.enter="classe"` e `animate.leave="classe"`. O valor é uma lista de classes, então uma animação pronta ou classes do Tailwind funcionam. O runtime espera a transição terminar antes de remover o elemento, inclusive quando é o servidor que o remove.
- **Prontas:** `fade-in`, `fade-out`, `slide-in`, `slide-out`, `scale-in`, `scale-out` e `shake`, no CSS que vem com a gem.
- **Listas:** com `[track]`, inserir, remover e reordenar animam sozinhos (FLIP). Na tag de um componente, o `[track]` também mantém o estado próprio dele junto do item.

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

### Hooks JavaScript

Para uma biblioteca JavaScript, o elemento recebe `hook="nome"`, e o módulo fica em `src/assets/hooks/nome.js`. O módulo exporta `mounted`, `updated` e `removed`, cada um recebendo o elemento. O morph não mexe no que está dentro desse elemento.

```js
// src/assets/hooks/tally.js
export function mounted(el) { /* attach the library to el */ }
export function updated(el) { /* el was redrawn by the morph */ }
```

O nome do hook aceita só letras minúsculas, dígitos, `_` e `-`; o hook de um kit de UI leva o nome do kit na frente (`acme/autosize`, veja [Kits de UI](#kits-de-ui)).

## Estilos

- **Estilo com escopo:** um `.css` ao lado de uma view ou de um componente (`cart.css` ao lado de `cart.html.erb`) vale só para ele. O compilador põe um atributo de escopo no HTML e nos seletores.
- **Estilo global:** `src/assets/application.css`, carregado pelo `boto_head`.

## Imagens e fontes

Imagens, ícones e fontes ficam no primeiro nível de `src/assets/`, ao lado do `application.css`, e são servidos em `GET /boto-web/assets/<nome>`. O layout escreve a URL deles com `asset_path`:

```erb
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<link rel="icon" href="<%= asset_path("logo.svg") %>">
<title><%= title %></title>
<%== boto_head %>
</head>
<body>
<%== yield %>
</body>
</html>
```
{: data-file="gems/boto-rb-web/test/support/app/views/_layouts/application.html.erb" }

- **A URL:** `asset_path("logo.svg")` escreve `/boto-web/assets/logo.svg?v=<digest>`, com o prefixo do gateway na frente quando há um (`/storefront/boto-web/assets/logo.svg?v=...`). O `v` é o começo do SHA-256 do arquivo: um request com ele recebe `Cache-Control: public, max-age=31536000, immutable`, qualquer outro recebe `no-cache`. Arquivo alterado ganha outro `v`.
- **Só no layout:** o layout é o template que conhece o request (o prefixo do gateway, como o `boto_head`). Numa view ou num componente, use o CSS: `url("assets/logo.svg")` no `application.css` cai na mesma rota.
- **Quais arquivos:** nomes em minúsculas com letras, dígitos, `_` e `-`, terminados em `svg`, `png`, `jpg`, `jpeg`, `gif`, `webp`, `avif`, `ico` ou `woff2`. Subpastas não são servidas (`hooks/` tem rota própria), e qualquer outro arquivo responde 404.
- **Lidos no boot:** os arquivos são lidos uma vez e servidos da memória; em development, um arquivo alterado ou novo aparece sem reiniciar. Um arquivo acima de 2 MiB para o boot.
- **Nome que falta:** `asset_path` com um nome que não é servido levanta `Boto::Web::MissingAssetError`.
- **Segurança:** toda resposta leva `X-Content-Type-Options: nosniff`, e um SVG leva também `Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; sandbox`, para um SVG aberto sozinho não rodar script.

## Tailwind

Com `--css tailwind`, o `application.css` começa com:

```css
@import "tailwindcss";
@source "../views";
@source "../helpers";
```
{: data-file="apps/painel/src/assets/application.css" }

- **Classes escritas por extenso:** o scanner do Tailwind só acha as classes escritas inteiras no template (`class`, `[class.x]`, as chaves de `[class]` e `animate.enter`). Uma classe montada por interpolação, como `"bg-<%= cor %>-500"`, não é achada. `boto check` avisa quando vê uma.
- **O CSS gerado** vem da gem `tailwindcss-ruby` e, fora de `development`, sai minificado.

## Formulários

Uma view monta um formulário a partir do `body` de um endpoint (proposta 0069). `form :dish, Endpoint` lê o schema do body no boot, e cada campo escalar do primeiro nível vira um state da view, com o tipo e as restrições do campo e `required: false`. Cada campo ganha também um state `<campo>_error`, e o form ganha `dish_errors` para os erros que não são de um campo do form. Listas e schemas aninhados ficam de fora: a view os passa no `submit`.

```ruby
class DishSchema < Boto::Schema
  field :name, String, max: 40
  field :quantity, Integer, min: 1
  field :price, BigDecimal, precision: 6, scale: 2, required: false
  field :vegan, Boto::Boolean, required: false
  field :category, String
end

class Shop::Views::Dishes::New < Boto::View
  CATEGORIES = { "main" => "Prato principal", "dessert" => "Sobremesa" }.freeze

  form :dish, Shop::Dishes::Create # post "/dishes", body DishSchema

  action def save
    dish = submit(:dish) # nil num 422
    return unless dish

    browser.navigate("/dishes")
  end
end
```

- **`submit(:dish, **extra)`** limpa os erros, manda os campos (e o `extra`) como body pelo `call_endpoint` e devolve o retorno do endpoint. Num 422, põe a primeira mensagem de cada campo no `<campo>_error`, as outras mensagens em `dish_errors` com o caminho na frente (`items[0].quantity must be >= 1`), põe o foco no primeiro campo inválido e devolve `nil`. Os outros erros sobem como `Boto::View::EndpointError`.
- **`reset(:dish)`** esvazia os campos e limpa os erros.
- **`EndpointError#errors`** agrupa as mensagens de um 422 por param, para uma view que chama o `call_endpoint` ela mesma.
- **Recusado no boot:** endpoint sem `body`, endpoint `GET` ou `QUERY` e campo com nome de segredo (`password`, `token`, `secret`...): os states vão no snapshot, que é assinado mas não criptografado.

O template escreve o form com helpers. Eles são reescritos no boot em HTML comum com `[(model)]`, então um campo atualiza o que o lê a cada tecla, sem ida ao servidor:

```erb
<%= form :dish, submit: :save, class: "space-y-5" do |f| %>
  <%= f.errors %>
  <%= f.label :name, "Nome" %>
  <%= f.input :name %>
  <%= f.error :name %>
  <%= f.input :quantity %>
  <%= f.input :price %>
  <%= f.checkbox :vegan, "Vegetariano" %>
  <%= f.select :category, CATEGORIES, prompt: "Escolha" %>
  <%= f.submit "Salvar" %>
<% end %>
<p><%= name %></p>
```

| Helper | O que escreve |
|---|---|
| `form :dish, submit: :save` | `<form method="post">` que roda a ação, com o campo `authenticity_token` |
| `f.input :c`, `f.textarea :c` | o campo com `name`, `id="dish_c"`, `[(model)]`, `aria-invalid` e `aria-describedby` |
| `f.checkbox :c, "Rótulo"` | a caixa de seleção dentro do rótulo, nunca `required` |
| `f.select :c, CONSTANTE, prompt:` | as opções de um Hash, de pares ou de valores; com um state, `value:` e `label:` dão os campos do item |
| `f.label :c, "Texto"`, `f.error :c`, `f.errors` | o rótulo, a mensagem do campo (escondida enquanto não há) e a lista dos erros do form |
| `f.submit "Texto"` | o botão de envio |

- **Do schema:** `required` num campo obrigatório; `type` pelo tipo do campo (`number` para `Integer` e `BigDecimal`, `checkbox`, `date`, `datetime-local`, `text`); `min`/`max`, `minlength`/`maxlength`, `pattern` e `step` pela escala (`0.01` com `scale: 2`). Um atributo passado vence; `required: false` o tira.
- **Argumentos:** só literais, constantes e nomes de states, lidos no boot. O resto, um campo que o form não tem, `f.*` fora do form e um form dentro de outro param o boot com o arquivo e a linha.
- **Um componente no lugar de um campo:** `f.input :name, as: "boto-text-field"` (também `f.textarea`, `f.select` e `f.checkbox`) escreve a tag do componente, ligada ao state do campo com `[(model)]` (o componente precisa de um `model`). Ele passa, como props, só o que o componente declara entre `name`, `id`, `type`, `required`, `min`, `max`, `minlength`, `maxlength`, `step`, `pattern`, `options` e `error` (ligado ao `<campo>_error`). `f.submit "Salvar", as: "boto-button"` põe o texto como conteúdo do componente. Um seletor que não é componente, um componente sem `model` ou um componente de envio sem `<%= content %>` param o boot.
- **Sem JavaScript:** o form dos helpers precisa do runtime. Para um envio que funciona sem ele, escreva o `<form>` à mão (abaixo).

## Navegação

Um `<a href>` para uma view do mesmo projeto troca a página sem recarregar: o runtime busca o HTML, troca o `<body>` e atualiza o histórico. Para forçar a navegação comum, use `data-reload` no link. Links com `download` também seguem o caminho normal.

### Formulários sem JavaScript

Um `<form method="post">` funciona sem o runtime: post, redirect e get. O endpoint que o recebe tem `body Schema, form: true` e `redirects` (veja [Formulários HTML]({{ '/guide/endpoints/' | relative_url }}#formulários-html)): responde `303` e o navegador abre a página seguinte com um `GET`. O token do `:csrf` vai num campo oculto `authenticity_token`, com `csrf_token`, em qualquer template (view, componente ou layout). O logout do cabeçalho do `kitchen`:

```erb
<p class="text-sm" data-test="current-user"><%= me.email %> · <% if me.role == "cook" %>cozinheiro<% else %>garçom<% end %></p>
<form method="post" action="/logout">
  <input type="hidden" name="authenticity_token" [attr.value]="csrf_token">
  <button type="submit" class="rounded border px-3 py-1 text-sm">Sair</button>
</form>
```
{: data-file="examples/kitchen/apps/kitchen/src/views/_components/current_user.html.erb" }

## Kits de UI

Um kit de UI é uma gem com componentes, templates, hooks e CSS, escritos como num projeto web. Um projeto usa o kit declarando a gem no próprio `Gemfile` e rodando `boto bundle`; os componentes do kit passam a funcionar nos templates do projeto pelas tags. O kit só vale no projeto que declara a gem, mesmo no `boto run`, em que a solution inteira roda num processo, e a imagem do `boto deploy` leva só as gems do projeto:

```ruby
gem "boto-ui-acme"
```
{: data-file="apps/painel/Gemfile" }

```erb
<ui-button variant="outline" (click)="cancel">Cancelar</ui-button>
```
{: data-file="apps/painel/src/views/orders/index.html.erb" }

- **A tag:** o `selector` do kit com o prefixo do kit na frente, quando ele declara um (`Boto::Web::UI.define :acme, prefix: "ui"`): o seletor `button` vira `<ui-button>`. Sem prefixo, o seletor é a própria tag.
- **Hooks:** o hook de um kit leva o nome do kit na frente, `hook="acme/autosize"`, e o módulo é servido em `/boto-web/hooks/acme/autosize.js`. Na gem, o arquivo é `src/assets/hooks/autosize.js`. Os hooks do projeto mantêm o nome simples.
- **CSS:** o `application.css` do kit entra no CSS do projeto. Sem Tailwind, vem primeiro, então as regras do projeto o sobrescrevem; com Tailwind, vem depois do `@import "tailwindcss"`, e a pasta do kit entra como `@source`. Um kit que usa classes do Tailwind num projeto sem a `tailwindcss-ruby` para o boot, com o jeito de ligá-la.
- **Colisão:** dois componentes com a mesma tag, de dois kits ou de um kit e do projeto, param o boot, com as duas classes e as duas gems nomeadas. O `boto check` mostra os kits de cada projeto web numa linha (`ui kits: acme (boto-ui-acme, prefix ui)`) e falha numa colisão.

### O kit oficial

A gem `boto-rb-ui` é o kit oficial: o kit `:core`, com o prefixo `ui`. Declare-a no `Gemfile` do projeto e rode `boto bundle`. O CSS dela entra no CSS do projeto, e o `ui-dialog` passa a funcionar nos templates, sem configuração. A gem depende da `boto-rb-web`, que um projeto web já declara:

```ruby
gem "boto-rb-ui"
```
{: data-file="apps/painel/Gemfile" }

A maior parte do kit são classes, e não componentes, porque cada componente é uma raiz com estado e snapshot próprio, que é o preço certo para um diálogo e o errado para um botão. As classes vão no elemento nativo, valem na view, no componente, no layout e nos helpers de formulário, aceitam `(click)`, `[disabled]` e `aria-*` como qualquer tag, e não custam nada por request:

| Classe | Elemento | `data-variant` |
| --- | --- | --- |
| `ui-button` | `<button>` ou `<a>` | `outline`, `ghost`, `destructive`; `data-size="sm"` |
| `ui-badge` | `<span>` | `outline`, `destructive` |
| `ui-alert` | `<div>` | `destructive` |
| `ui-card` | qualquer bloco | |
| `ui-table` | `<table>` | |
| `ui-field` | um bloco com label, campo e erro | |
| `ui-input` | `<input>`, `<textarea>`, `<select>` | |

Sem `data-variant`, vale o visual padrão. O `ui-input` ganha a borda de erro pelo `aria-invalid` que o `f.input` já escreve, e o `f.error` ganha a cor dentro do `ui-field`:

```erb
<%= form :dish, submit: :save do |f| %>
  <%= f.errors class: "ui-alert", "data-variant": "destructive" %>
  <div class="ui-field">
    <%= f.label :price, "Preço" %>
    <%= f.input :price, class: "ui-input" %>
    <%= f.error :price %>
  </div>
  <%= f.submit "Salvar", class: "ui-button" %>
<% end %>
```
{: data-file="apps/painel/src/views/dishes/new.html.erb" }

O `ui-dialog` é o único componente, porque é o único com comportamento:

```erb
<button type="button" class="ui-button" (click)="confirming = true">Excluir</button>

<ui-dialog [(model)]="confirming" title="Excluir o prato?">
  <p>Isso não pode ser desfeito.</p>
  <button type="button" class="ui-button" data-variant="destructive" (click)="destroy">Excluir</button>
</ui-dialog>
```
{: data-file="apps/painel/src/views/orders/index.html.erb" }

- **`[(model)]`** liga o diálogo a um state da view: `true` abre, `false` fecha, e o Esc grava `false`.
- **`title`** é o título visível e o nome acessível.
- É o `<dialog>` nativo aberto com `showModal()`, então o navegador mantém o foco dentro dele, devolve o foco ao fechar e cuida do Esc e do fundo inerte.

As cores e o raio são tokens, então o projeto muda o visual no próprio CSS:

```css
:root {
  --ui-primary: #0f766e;
  --ui-radius: 0.25rem;
}
```
{: data-file="apps/painel/src/assets/application.css" }

- **Tokens:** `--ui-background`, `--ui-foreground`, `--ui-muted-foreground` (texto secundário), `--ui-border`, `--ui-primary`, `--ui-primary-foreground`, `--ui-destructive`, `--ui-destructive-foreground` e `--ui-radius`.
- **Tema escuro:** com `<html data-theme="dark">`. Um token trocado no `:root` vale nos dois temas; para o escuro ter outro valor, troque o token em `[data-theme="dark"]` também.
- **O projeto vence sempre:** as regras do kit ficam em `@layer components`. O CSS do projeto fora de camada as sobrescreve, e com Tailwind as utilities também.

### Campos agrupados com um kit

Um kit pode agrupar campos de formulário como o `Field` do shadcn/ui: os componentes dele só têm `content`, e os helpers `f.*` ficam dentro deles. O rótulo e o erro ficam com os helpers, porque o `aria-describedby` do `f.input` aponta para o `id` que o `f.error` cria:

```erb
<%= form :dish, submit: :save do |f| %>
  <ui-field-set legend="Prato">
    <ui-field description="Em reais">
      <%= f.label :price, "Preço" %>
      <%= f.input :price, as: "ui-input" %>
      <%= f.error :price, class: "text-sm text-destructive" %>
    </ui-field>
  </ui-field-set>
<% end %>
```
{: data-file="apps/painel/src/views/dishes/new.html.erb" }

```erb
<div class="field grid gap-2"><%= content %>
  <p [hidden]="description.nil?" class="text-sm text-muted-foreground"><%= description %></p>
</div>
```
{: data-file="boto-ui-acme/lib/boto/ui/acme/src/views/_components/field.html.erb" }

```css
/* o estado de inválido vem do aria-invalid que o f.input escreve */
.field:has([aria-invalid="true"]) { color: var(--destructive); }
```
{: data-file="boto-ui-acme/lib/boto/ui/acme/src/views/_components/field.css" }

- **Os `f.*` dentro do conteúdo de um componente funcionam:** o form é reescrito antes da compilação, e o conteúdo é da view.
- **O inválido vem do `aria-invalid`** que o `f.input` já escreve, então o `ui-field` não recebe o erro como `prop`.
- **A legenda é uma `prop` de texto,** porque esta versão não tem slots com nome.

### Criar um kit

```sh
boto plugin new boto-ui-acme --ui acme --prefix ui
```

O gerador cria o kit dentro da gem: o `ui.rb` (o marcador que o `Boto::Web::UI` procura), um componente `button` com o template e o CSS, a pasta `hooks/`, o `application.css` e um teste que renderiza o componente sem app. Os componentes carregam sob `Boto::UI::Acme::Components`, então o nome do kit fica fora do namespace de todo projeto.

```
boto-ui-acme/
├── lib/boto/ui/acme/ui.rb                       # Boto::Web::UI.define :acme, prefix: "ui"
└── lib/boto/ui/acme/src/
    ├── components/button.rb                     # Boto::UI::Acme::Components::Button
    ├── views/_components/button.html.erb        # o template do componente
    ├── views/_components/button.css             # o estilo com escopo do componente
    └── assets/
        ├── application.css                      # CSS global do kit
        └── hooks/                               # os módulos JavaScript do kit
test/components/button_test.rb                   # Boto::Component.render, sem app
```
{: data-file="boto-ui-acme/" }

- `--prefix` precisa de `--ui`, e `boto` é um prefixo reservado. O gemspec gerado depende de `boto-rb-web`.

## Atualizações ao vivo

Uma view ou um componente assina um canal com `subscribe`, e uma operation publica nele com `publish` (o plugin `:pubsub` precisa estar em `config/plugins.rb`):

```ruby
# frozen_string_literal: true

module Shop
  module Views
    module Orders
      # The list follows the "orders" channel: each message runs the endpoint again and mounts its new return.
      class Index < Boto::View
        state :orders, [Shop::Orders::Order], default: [], readonly: true

        subscribe { "orders" }

        def mount(orders)
          self.orders = orders
        end
      end
    end
  end
end
```
{: data-file="gems/boto-rb-web/test/e2e/fixture/apps/shop/src/views/orders/index.rb" }

```ruby
# frozen_string_literal: true

module Shop
  module Orders
    # The list the view mounts; the view's "orders" subscription runs this endpoint again on each message.
    class Index < Boto::Endpoint
      get "/orders"
      returns [Shop::Orders::Order]

      def call = Shop::Orders::Store.shared.all
    end
  end
end
```
{: data-file="gems/boto-rb-web/test/e2e/fixture/apps/shop/src/endpoints/orders/index.rb" }

```ruby
# After changing the orders, the operation signals the channel
publish("orders", :changed, nil)
```

- **O evento só avisa:** a mensagem não entra no state. Ao chegar, o servidor roda de novo o endpoint da view, com os params assinados, e monta o retorno novo; só os states que mudaram voltam ao navegador. Um componente com `subscribe` faz o mesmo com o `source` dele.
- **`refresh`:** numa view, é o `reload`. Num componente, roda o `mount` de novo com o retorno do `source`.
- **States que o `mount` não atribui** (um menu aberto, o texto que o usuário está digitando) continuam como estão.
- **Sem `:pubsub`:** a página nunca recebe nada; `boto check` avisa.

## Telemetria

Com `plugin.use :telemetry` em `config/plugins.rb` (e a gem `boto-rb-telemetry` no Gemfile do projeto), o monitor da management UI mostra uma linha por página e uma por ação, refresh, bloco e mount, no formato `POST /_boto/web/<classe>#<nome>`, e a aba Serviços lista as páginas com o selo `page`. O template não liga o plugin. Veja [Telemetria]({{ '/guide/telemetry/' | relative_url }}).

## Testes

Endpoints são testados chamando `call` direto, como o teste que o `boto g view` gera para o endpoint:

```ruby
value = Painel::Home::Index.new.call
```

Uma view é testada com `build`, que recebe o valor que o endpoint devolve e roda o `mount`. `Boto::Component.render` devolve o HTML do template, como a página o renderiza, sem app nem servidor. Este é o teste que o template `web` gera:

```ruby
# frozen_string_literal: true

require "test_helper"

class PainelHomeViewTest < Minitest::Test
  def test_mount_takes_the_count_and_renders_it
    view = Painel::Views::Home::Index.build({ count: 3 })

    assert_equal 3, view.count
    assert_includes Boto::Component.render(view), "Count: 3"
  end
end
```
{: data-file="apps/painel/test/views/home/index_test.rb" }

As ações são métodos comuns e podem ser chamadas direto na view montada:

```ruby
view = Painel::Views::Home::Index.build({ count: 0 })
view.bump(by: 2)
assert_includes Boto::Component.render(view), "Count: 2"
```

- **`call_endpoint` e `reload`** precisam de um invoker de endpoints. Passe `invoker:` para `build`: um objeto que responde a `call(endpoint, **params)` com o retorno serializado, ou levanta um `Boto::Error`. Os testes da própria view (`test/boto/view_test.rb` no `boto-rb-web`) usam um dublê desse tipo.
- **Cookies e comandos do `browser`** precisam do request: num teste montado sem request, `set_cookie` levanta erro, e os comandos do `browser` são recusados fora de uma ação. Teste-os pela pilha Rack, como abaixo.
- **Um componente com `source`** também é montado com `invoker:`, e o `mount` dele recebe o retorno desse invoker.
- **Uma página é testada pela pilha Rack,** com o endpoint e a view juntos:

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

`boto g view` e `boto g component` geram os testes deles com um `flunk` de propósito: eles falham até você escrever a asserção. `--skip-tests` não gera os arquivos.

## Gerando views e componentes

```bash
boto g view painel orders/show            # o endpoint GET /orders/:id (se faltar), o schema, a view e os testes
boto g view painel orders/index get /orders
boto g component painel cart --source orders/show   # src/components/cart.rb, o template e o teste
```

Os geradores só funcionam em projetos `web`.

- `boto g view` escreve a view em `views/` e o template ao lado dela. Se o projeto não tem um endpoint com esse nome, ele escreve o endpoint também, em `endpoints/`, com o schema dele e o teste do endpoint, que chama `call` direto. Se o endpoint existe, só a view é escrita.
- Uma view é uma página: `boto g view` aceita só rotas `get`. Para outro verbo, escreva um endpoint com `boto g endpoint`, que é o mesmo num projeto web.
- `boto g component` escreve o componente em `components/`, com a tag `boto-cart`, e o template em `views/_components/`. `--source` nomeia um endpoint do projeto (`orders/show`), e o componente monta a partir dele: o gerador recusa um endpoint que não existe.

## Migrando do `Boto::PageEndpoint`

A classe de página da versão anterior saiu. Uma página que a usava vira um endpoint e uma view:

1. **Mantenha a rota no endpoint.** Reescreva o arquivo em `endpoints/` como um `Boto::Endpoint`, com o `get`, o `param` e um schema em `returns`, e mova a carga de dados do `mount` para o `call` dele.
2. **Crie a view em `views/`,** com o mesmo caminho: `endpoints/orders/index.rb` espelha `views/orders/index.rb`. Mova para ela os states, o `layout`, o `title` e as ações, e escreva o `mount(value)` com o retorno do endpoint. O template continua onde está, em `views/`.
3. **Troque as operations e os repositories das ações por `call_endpoint`.** Cada escrita ganha um endpoint com o verbo e o schema dela, que carrega o `:auth`, o `authorize` e o `rate_limit` do projeto.
4. **Leve as leituras do request para o endpoint:** os cookies que a página lia por `request` viram `cookie :nome` e `get_cookie` no endpoint; `principal` e o `authorize` são do endpoint. A view guarda os cookies que grava nas ações (`set_cookie`).
5. **Mantenha o `subscribe`.** A view e o componente mantêm o canal. O evento roda o endpoint de novo, não o `mount` com o código de negócio.
6. **Rode o `boto check`.** A checagem `view_layer` precisa passar, e cada aviso aponta um arquivo. Depois rode os testes: o endpoint é testado com `call`, e a view com `build`.

## Segurança

- **Endpoint primeiro:** toda alteração de dados passa por um endpoint, com o `:auth`, o `authorize` e o `rate_limit` dele, inclusive as que partem de uma ação de uma view. Uma view não tem como alcançar um repository ou uma operation.
- **Tempo real sem vazamento:** o evento publicado não entra na view. A view roda o endpoint dela de novo, com o `:auth` e o `authorize`. Assinar o canal de outro cliente só revela que algo mudou, nunca o dado; um nome de canal com um id que o cliente não adivinha esconde até isso.
- **`source` de componente:** roda com o principal do request e os plugins do endpoint, como o `call_endpoint`.
- **Snapshot assinado:** cada página e cada resposta de ação carrega um snapshot assinado com HMAC-SHA256. Ele guarda a classe, os params, os states `readonly` e o caminho dos componentes. Um snapshot adulterado recebe um `400` e nada roda.
- **Validade:** o snapshot expira em 12 horas por padrão. Cada resposta traz um snapshot novo, então uma página em uso nunca expira. Um snapshot vencido recebe um `400` com o motivo `expired`: o runtime busca a página de novo e repete a ação uma vez. Se falhar de novo, o erro aparece como o de qualquer ação. O prazo é configurável com `app.web snapshot_ttl:` (veja [Configuração]({{ '/reference/configuration/' | relative_url }})).
- **Chave:** a chave vem de `BOTO_SECRET_KEY` (veja [Variáveis de ambiente]({{ '/reference/environment/' | relative_url }})). Fora de `development`, o projeto não sobe sem ela, e `boto deploy` recusa um projeto web sem a chave. Em `development`, `boto run` gera uma e a grava no `.env.development.local` do projeto, que fica fora do git, então reiniciar o servidor não invalida as páginas abertas. Cada uso (snapshot, sessions) tem a própria subchave, derivada com HKDF.
- **O state fica visível:** ele vai para o navegador, e o mesmo vale para um `store:`. Um valor em `:local`, `:session` ou `:cookie` é texto puro no navegador. Nunca guarde um segredo num `state`. `boto check` avisa sobre states com nomes como `password`, `token` e `secret`.
- **Cookies de um state `store: :cookie`** são legíveis pelos scripts do navegador (não são `HttpOnly`). Use-os só para apresentação, como o tema.
- **Sessão num state:** o que uma página copia de `request.session` ou de um cookie `http_only` para um `state` fica visível no navegador. Guarde na `request.session`, que é criptografada. O cookie do `:sessions` é recusado por `set_cookie` e `delete_cookie`.
- **Entrada do navegador:** states alterados pelo cliente, argumentos de ação (`arg`), o `event` de uma ação e props de filhos são coagidos pelos tipos, com um `422` quando inválidos. Nada neles decide permissão: o endpoint chamado por `call_endpoint` confere de novo. `readonly` só muda no servidor, e só `action def` pode ser chamado.
- **Open redirect:** `browser.navigate` e `browser.replace` aceitam só caminhos do mesmo site.
- **Plugins:** `:sessions` guarda a sessão num cookie assinado e criptografado, `:csrf` exige o token em cada ação, e `:secure_headers` põe os headers de segurança. Os três estão em [Plugins]({{ '/reference/plugins/' | relative_url }}). `:csrf` cobre as ações da view, que passam pela pilha própria da view.

## Avisos do `boto check`

`boto check` falha, com status de saída `1`, numa view ou componente que alcança uma operation, um repository ou um model (veja [A regra é conferida](#a-regra-é-conferida)), e num layout que pede ao `asset_path` um nome que o `src/assets/` não serve, com arquivo e linha. Ele também aponta, sem falhar, estes casos:

- uma view cujo endpoint não tem rota (a página nunca é alcançada);
- uma view sem o endpoint espelhado ao lado dela em `endpoints/`;
- um template em `views/` que nenhuma página renderiza;
- uma leitura que cai no servidor, com arquivo e linha;
- um `client def` fora do subconjunto;
- uma classe do Tailwind montada por interpolação;
- um state com o nome de um segredo;
- um atributo na tag de um componente que não é uma prop dele, com arquivo e linha;
- uma view ou um componente que usa `subscribe` num projeto sem `:pubsub`;
- um arquivo no primeiro nível de `src/assets/` que não é servido (veja [Imagens e fontes](#imagens-e-fontes)).
