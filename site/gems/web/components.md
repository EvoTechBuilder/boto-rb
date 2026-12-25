---
title: Components
parent: Web
grand_parent: Gems
lang: en
permalink: /gems/web/components/
nav_order: 3
---

# Components

A component is a reusable piece of a screen, with state and actions of its own, that a page uses by its tag.

A component has a `selector`, which is the name of the tag the parent uses. A `prop` is the value the parent passes:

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

When the parent changes `label` in the browser, the child re-renders at once and the server receives a refresh with the new prop. The child never assigns to the parent's state: it only receives the prop.

- **Default:** `prop :tone, String, default: "neutral"` is the value when the tag does not pass the prop. Without `default:`, it is `nil`.
- **Literal or expression:** `tone="warning"` passes the text, coerced by the type of the prop; `[tone]="order.tone"` passes an expression of the parent. A literal that the type refuses stops the boot, with the file and the line.
- **Only props arrive:** the component draws its own elements, so an attribute that is not a prop (`class`, `aria-label`) reaches none of them. `boto check` warns with the file and the line.

A child can also appear in a row the browser rendered, such as an `each` that gets one more item. Its tag arrives empty, with no snapshot: the runtime asks the server for it (the server checks the class against the templates and coerces the props), fills the tag with the child's HTML and mounts it.

| Piece | View | Component | What it is for |
|---|---|---|---|
| `get`, `post`... and `param` | no (they are the endpoint's) | no | route and params, in the endpoint |
| `layout` | yes | no | the layout from `_layouts/` |
| `cookies`, `set_cookie`, `delete_cookie` | yes | yes | the browser's cookies (see [Browser objects]({{ '/gems/web/pages/' | relative_url }}#browser-objects)) |
| `selector "boto-cart"` | no | yes | the name of the component's tag |
| `prop :name, Type` | no | yes | value the parent passes, typed |
| `source Endpoint, param: :prop` | no (the endpoint is the mirror) | yes | data from an endpoint of its own |
| `state :name, Type, default:` | yes | yes | reactive state, in the browser and on the server |
| `computed def` | yes | yes | derived value, in Ruby |
| `action def` | yes | yes | what runs on the server |
| `arg :name, Type` | yes | yes | type of an argument of the action right below |
| `call_endpoint`, `reload` | yes | yes | calls an endpoint; the view reloads its own |
| `emit :event, **data` | no | yes | tells the parent an event happened |
| `mount(value)` | yes, with the endpoint's return | yes, with the source's return (if any) | initial load on the server |
| `subscribe { "channel" }` | yes | yes | live updates |

`prop` was called `input` up to 2.4. `input` still works as a deprecated alias: the boot warns once per class in development and test, `boto check` lists each declaration, and it goes away in 4.0.

## The four roles of a component

A component has one of four roles, and the rule is the same in all of them: data from the server reaches a component only through an endpoint.

1. **Presentation only.** It receives `prop`s and draws them, with no endpoint and no action. Most components are this: the `shop-badge` above.
2. **Local state and actions that write.** The text the user types is the component's state, and it goes nowhere until it is sent. The action calls `call_endpoint` with the endpoint that writes the data, so the endpoint's `:auth`, `authorize` and schema apply. A `422` comes back as `Boto::View::EndpointError`, and the component shows its messages without leaving the screen. On success it tells the parent with `emit`. The component knows only the endpoint, not the operations behind it. The `call_endpoint` of a component is the same one shown in the [actions of a view]({{ '/gems/web/pages/' | relative_url }}#actions).
3. **Data of its own, the same on every page: `source`.** The signed-in user in the layout is the example. The component declares an endpoint without params, and its `mount` receives the return. On the page, the server runs the page's endpoint and the component's `source` in sequence, each with its own `:auth` and `authorize`:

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

4. **Data of its own that depends on a prop, and live updates: `source` with params and `subscribe`.** The `source` takes its params from the component's props (`id: :product_id` maps the endpoint's `id` to the prop `product_id`). A `subscribe` on the same component runs the `source` again when the channel says something. The event carries no data: it only signals.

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

- **`emit`:** the component tells the parent an event happened: `emit :name, **data`. The data is collected in the response, and the parent reacts with `(name)` in its template.

### What the `source` (and the `call_endpoint`) accepts

The boot checks a `source` and names the class and the endpoint in the message:

1. **Only an endpoint of the same project.** The endpoint runs with the plugins, the `:auth` and the configuration of its own project. A source that is not an endpoint of the app is refused (`is not an endpoint of this app`). To show data of a referenced project, the endpoint of the project calls the operation of the ref:

   ```ruby
   # apps/storefront/src/endpoints/products/index.rb (storefront refs sales)
   class Storefront::Products::Index < Boto::Endpoint
     get "/products"
     returns [Sales::ProductSchema]

     def call = Sales::Products::List.call.value!
   end
   ```
   The same rule holds for `call_endpoint`.
2. **Only reads: `get` or `query`.** The `source` runs at the mount and at each `subscribe` signal, without the user asking; a `post` would write at each reload. Writing is the job of `call_endpoint`, in an action, and it accepts any verb.
3. **With `returns`.** The `mount` receives the return serialized by the schema; without a contract, the boot refuses.
4. **Every required param mapped.** In `source ShopProject::Products::Stock, id: :product_id`, each required param of the endpoint comes from a `prop` of the component, or from a fixed value. A param missing, or a prop that the component does not declare, stops the boot with both names.
5. **No stream.** An endpoint with `events` (SSE) is not a `source`. The live update of a component is the `subscribe`, which runs the `source` again.

The same endpoint can be the `source` of a component and an endpoint of the public API (the `Me::Show` of the fixture serves both). It runs with the endpoint's plugins (`:auth`, `authorize`, `rate_limit`) and with the principal of the request. A 403 or a 404 of the `source` at the mount is the error page; on a `subscribe` signal, the component keeps its last state and the error goes to the log.

An endpoint with [`redirects`]({{ '/guide/endpoints/' | relative_url }}#redirect) comes back to `call_endpoint` as a `Boto::Endpoint::Redirect` (`location`, `status`), without being followed. The action decides what to do, for example navigate:

```ruby
action def checkout
  receipt = call_endpoint(ShopProject::Checkout::Start)
  browser.navigate(receipt.location)
end
```
{: data-file="gems/boto-rb-web/test/support/shop/src/views/products/index.rb" }

## Content in a component's tag

A component whose template has `<%= content %>` takes content in its own tag. The content belongs to whoever wrote it: its states and actions are the page's (or the parent component's), and the child only decides where it goes.

```erb
<%# the page, with state :note and action def rename %>
<boto-card [title]="'Order'">
  <p><%= note %></p>
  <button (click)="rename">Rename</button>
</boto-card>

<%# the template of boto-card %>
<section class="card">
  <h2><%= title %></h2>
  <%= content %>
</section>
```

- **On the server**, the content goes inside the child, where its template puts `<%= content %>`, wrapped in a `<boto-content>`.
- **In the browser**, the child's redraw keeps the content as it is, and the parent's redraw updates only the content. A click inside it runs the parent's action.
- **Errors at boot:** content in the tag of a component with no `<%= content %>`, and `<%= content %>` in a view.

### `model`: a component bound to a state of its parent

`model :value, Type` is a state the parent can bind with `[(model)]`, as it binds an `<input>`. A component has one `model` at most.

```ruby
class Shop::Components::TextField < Boto::Component
  selector "boto-text-field"
  model :value, String
  prop :label, String
end
```

```erb
<%# the page, with state :name %>
<boto-text-field [(model)]="name" [label]="'Name'"></boto-text-field>

<%# the template of boto-text-field %>
<label><%= label %> <input [(model)]="value"></label>
```

- **Both ways:** what the child writes in `value` (typed, or in one of its actions) goes to the page's `name`, through the type of `name`; what the page writes in `name` reaches the child's `value`.
- **Errors at boot:** `[(model)]` on the tag of a component with no `model`, and two `model` in one class.
