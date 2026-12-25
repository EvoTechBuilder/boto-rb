---
title: O template
parent: Web
grand_parent: Gems
lang: pt-BR
permalink: /gems/web/template/
nav_order: 4
---

# O template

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

## O que reage no navegador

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

## Hooks JavaScript

Para uma biblioteca JavaScript, o elemento recebe `hook="nome"`, e o módulo fica em `src/assets/hooks/nome.js`. O módulo exporta `mounted`, `updated` e `removed`, cada um recebendo o elemento. O morph não mexe no que está dentro desse elemento.

```js
// src/assets/hooks/tally.js
export function mounted(el) { /* attach the library to el */ }
export function updated(el) { /* el was redrawn by the morph */ }
```

O nome do hook aceita só letras minúsculas, dígitos, `_` e `-`; o hook de um kit de UI leva o nome do kit na frente (`acme/autosize`, veja [Kits de UI]({{ '/gems/web/ui-kits/' | relative_url }})).
