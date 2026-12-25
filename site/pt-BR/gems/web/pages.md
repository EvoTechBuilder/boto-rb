---
title: Páginas e views
parent: Web
grand_parent: Gems
lang: pt-BR
permalink: /gems/web/pages/
nav_order: 2
---

# Páginas e views

Uma página é um endpoint, que dá os dados, mais uma view, que os mostra e responde ao que o usuário faz.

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

## Ações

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
- **`browser`:** os comandos da ação rodam no navegador, depois dos estados da resposta (veja [Objetos do navegador](#objetos-do-navegador)).

## Objetos do navegador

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

## Navegação

Um `<a href>` para uma view do mesmo projeto troca a página sem recarregar: o runtime busca o HTML, troca o `<body>` e atualiza o histórico. Para forçar a navegação comum, use `data-reload` no link. Links com `download` também seguem o caminho normal.
