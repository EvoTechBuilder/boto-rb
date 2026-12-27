---
title: Formulários
parent: Web
grand_parent: Gems
lang: pt-BR
permalink: /gems/web/forms/
nav_order: 5
---

# Formulários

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
| `f.select :c, CONSTANTE, prompt:` | as opções de um Hash, de pares ou de valores; um Hash de Hashes faz grupos (`<optgroup>`); com um state, `value:` e `label:` dão os campos do item |
| `f.label :c, "Texto"`, `f.error :c`, `f.errors` | o rótulo, a mensagem do campo (escondida enquanto não há) e a lista dos erros do form |
| `f.submit "Texto"` | o botão de envio |

Um Hash de Hashes faz um `<optgroup>` por chave, com o Hash de dentro como opções:

```ruby
CATEGORIES = { "Fruits" => { "apple" => "Apple" } }
```

- **Do schema:** `required` num campo obrigatório; `type` pelo tipo do campo (`number` para `Integer` e `BigDecimal`, `checkbox`, `date`, `datetime-local`, `text`); `min`/`max`, `minlength`/`maxlength`, `pattern` e `step` pela escala (`0.01` com `scale: 2`). Um atributo passado vence; `required: false` o tira.
- **Argumentos:** só literais, constantes e nomes de states, lidos no boot. O resto, um campo que o form não tem, `f.*` fora do form e um form dentro de outro param o boot com o arquivo e a linha.
- **Um componente no lugar de um campo:** `f.input :name, as: "boto-text-field"` (também `f.textarea`, `f.select` e `f.checkbox`) escreve a tag do componente, ligada ao state do campo com `[(model)]` (o componente precisa de um `model`). Ele passa, como props, só o que o componente declara entre `name`, `id`, `type`, `required`, `min`, `max`, `minlength`, `maxlength`, `step`, `pattern`, `options` e `error` (ligado ao `<campo>_error`). `f.submit "Salvar", as: "boto-button"` põe o texto como conteúdo do componente. Um componente sem `model` mas com `<%= content %>` recebe o elemento nativo do helper como conteúdo, e todas as opções da chamada vão para esse elemento: é assim que o `ui-select` envolve o `f.select`. Um seletor que não é componente, um componente sem `model` e sem `<%= content %>` ou um componente de envio sem `<%= content %>` param o boot.
- **Sem JavaScript:** o form dos helpers precisa do runtime. Para um envio que funciona sem ele, escreva o `<form>` à mão (abaixo).

## Formulários sem JavaScript

Um `<form method="post">` funciona sem o runtime: post, redirect e get. O endpoint que o recebe tem `body Schema, form: true` e `redirects` (veja [Formulários HTML]({{ '/guide/endpoints/' | relative_url }}#formulários-html)): responde `303` e o navegador abre a página seguinte com um `GET`. O token do `:csrf` vai num campo oculto `authenticity_token`, com `csrf_token`, em qualquer template (view, componente ou layout). O logout do cabeçalho do `kitchen`:

```erb
<p class="text-sm" data-test="current-user"><%= me.email %> · <% if me.role == "cook" %>cozinheiro<% else %>garçom<% end %></p>
<form method="post" action="/logout">
  <input type="hidden" name="authenticity_token" [attr.value]="csrf_token">
  <button type="submit" class="rounded border px-3 py-1 text-sm">Sair</button>
</form>
```
{: data-file="examples/kitchen/apps/kitchen/src/views/_components/current_user.html.erb" }
