---
title: The template
parent: Web
grand_parent: Gems
lang: en
permalink: /gems/web/template/
nav_order: 4
---

# The template

The template is ERB, with the same escaping rules: `<%= %>` escapes, and the `if`, `each` and `each_with_index` blocks are Ruby. The attributes with `(`, `[` and `hook` get the runtime's behavior:

| What | Syntax | Example |
|---|---|---|
| Event | `(event)` | `(click)="bump(by: 1)"` |
| Modifiers | `.prevent`, `.stop`, `.enter`, `.esc`, `.debounce` or `.debounce.N` (ms) | `(input.debounce.300)="save"` |
| Event data | `event` | `(input)="query = event.value"` |
| Property | `[prop]` | `[disabled]="items.empty?"` |
| Class, style, attribute | `[class.x]`, `[style.x]`, `[attr.x]` | `[class.active]="tab == 'a'"` |
| Several classes | `[class]` with a Hash | `[class]="{ 'w-1/2' => open }"` |
| Two-way | `[(model)]` | `<input [(model)]="coupon">` |
| List item | `[track]` | `<li [track]="item.id">` |
| Child component | the tag of the `selector` | `<shop-badge [label]="label">` |
| Loading | `pending?(:action)` | `[disabled]="pending?(:apply_coupon)"` |
| JavaScript library | `hook="name"` | `<div hook="tally">` |

A real example, from the `shop` fixture:

```erb
<input data-test="coupon" [(model)]="coupon" placeholder="Cupom">
<button data-test="apply-coupon" (click)="apply_coupon" [disabled]="pending?(:apply_coupon)">Aplicar</button>
```

Rules of the template:

- **One command per event:** `(event)` takes an action or an assignment to a state. Two commands separated by `;` are refused at boot; more than one step becomes an `action def`.
- **One exchange at a time:** the actions, refreshes and server blocks of a component go one after the other, each with the snapshot the previous answer brought; two quick clicks do not start from the same state. A click or submit made before the component's module loads runs when it mounts.
- **Who changes what:** on the left of `=`, the name is always a state of the owner of the template. The parent never assigns to the child's state: it passes a `[prop]`.
- **`emit`:** the child tells the parent with an event, and the parent reacts with `(event)`. With `**event`, the event's data goes through as it is, and the parent's action handles it as untrusted input.

## What reacts in the browser

The compiler reads the template and the body of the `computed def` methods and decides, block by block, from the type of each expression. What it can type from start to end goes to the browser; the rest stays on the server.

- **In the browser:** states, props, params and the fields declared in the schemas (`item.name`); literals, comparisons, `&&`, `||`, `!`, arithmetic (`/` and `%` only between integers, rounding down as in Ruby), ternary and interpolation; `nil?`, `empty?`, `any?`, `all?`, `none?`, `size`, `length`, `count`, `first`, `last`, `sum`, `map`, `select`/`filter`, `reject`, `find` and `sort_by`; `strip`, `upcase`, `downcase`, `start_with?`, `end_with?` and `to_s`; decimals with `+`, `-`, `*` and comparisons (no `/`); `csrf_token`, which reads the page's `<meta name="csrf-token">`; and the client helpers.
- **On the server:** constants (repositories, operations), methods outside the list and any expression of unknown type. The block stays on the server: when a state it reads changes, the browser asks for the render of that block only.

Nothing breaks outside the subset; a request just appears in between. `boto check` lists each read that falls to the server, with file and line.

## Helpers

The series helpers work on both sides: `currency`, `number`, `date`, `time`, `pluralize` and `truncate`. The project creates its own in `src/helpers/`, with `extend Boto::Helper`:

```ruby
# frozen_string_literal: true

module Painel::Helpers::Money
  extend Boto::Helper

  client def brl(value) = "R$ #{number(value, precision: 2)}"
  def status_label(order) = "Status: #{order.status}"
end
```
{: data-file="apps/painel/src/helpers/money.rb" }

- Every module in `src/helpers/` goes into the templates of the project's views and components on its own. The helpers of another project do not.
- `client def` marks a helper that also runs in the browser. Its body must fit the subset; `boto check` reports what does not fit.
- Without `client`, the helper runs only on the server, and so does the block that uses it.
- A repeated name, or one equal to a series helper, is refused at boot.

## Animations and lists

- **Enter and leave:** `animate.enter="class"` and `animate.leave="class"`. The value is a list of classes, so a ready-made animation or Tailwind classes both work. The runtime waits for the transition to end before removing the element, including when the server is the one removing it.
- **Ready-made:** `fade-in`, `fade-out`, `slide-in`, `slide-out`, `scale-in`, `scale-out` and `shake`, in the CSS that ships with the gem.
- **Lists:** with `[track]`, inserting, removing and reordering animate on their own (FLIP). On a component's tag, `[track]` also keeps the component's own state with its item.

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

## JavaScript hooks

For a JavaScript library, the element takes `hook="name"`, and the module lives at `src/assets/hooks/name.js`. The module exports `mounted`, `updated` and `removed`, each receiving the element. The morph does not touch what is inside that element.

```js
// src/assets/hooks/tally.js
export function mounted(el) { /* attach the library to el */ }
export function updated(el) { /* el was redrawn by the morph */ }
```

The hook name accepts only lowercase letters, digits, `_` and `-`; a UI kit's hook adds the kit in front (`acme/autosize`, see [UI kits]({{ '/gems/web/ui-kits/' | relative_url }})).
