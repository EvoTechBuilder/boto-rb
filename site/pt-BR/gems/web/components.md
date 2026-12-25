---
title: Componentes
parent: Web
grand_parent: Gems
lang: pt-BR
permalink: /gems/web/components/
nav_order: 3
---

# Componentes

Um componente é um pedaço de tela reutilizável, com estado e ações próprios, que uma página usa pela tag.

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
| `cookies`, `set_cookie`, `delete_cookie` | sim | sim | os cookies do navegador (veja [Objetos do navegador]({{ '/gems/web/pages/' | relative_url }}#objetos-do-navegador)) |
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

## Os quatro papéis de um componente

Um componente tem um dos quatro papéis, e a regra é a mesma em todos: dado do servidor chega a um componente só por um endpoint.

1. **Só apresentação.** Ele recebe `prop`s e desenha, sem endpoint e sem ação. A maioria dos componentes é assim: o `shop-badge` acima.
2. **Estado local e ações que gravam.** O texto que o usuário digita é o estado do componente, e não vai a lugar nenhum até ser enviado. A ação chama `call_endpoint` com o endpoint que grava os dados, e assim valem o `:auth`, o `authorize` e o schema dele. Um `422` volta como `Boto::View::EndpointError`, e o componente mostra as mensagens sem sair da tela. No sucesso, ele avisa o pai com `emit`. O componente conhece só o endpoint, não as operations por trás dele. O `call_endpoint` de um componente é o mesmo que aparece nas [ações de uma view]({{ '/gems/web/pages/' | relative_url }}#ações).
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

## Conteúdo na tag de um componente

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
