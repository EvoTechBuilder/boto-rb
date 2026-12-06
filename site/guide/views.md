---
title: Views and components
parent: Guide
lang: en
permalink: /guide/views/
nav_order: 17
---

# Views and components

Views are pages with a route, and components are reusable pieces of a screen. Both have reactive state, actions that run on the server and an ERB template. What the template can read in the browser becomes JavaScript and reacts without a request; the rest runs on the server. This page covers the folders of a web project, the DSL, the template, the helpers, the animations, the styles, the live updates, the tests and the security.

Experimental: the API of views and components can change in a minor version, with a note in the CHANGELOG, until 1.0.
{: .warning }

## Creating a web project

```bash
boto add web painel
boto add web painel --css tailwind
```

The `web` template generates a `home` page with a counter, a layout and the security plugins in `config/plugins.rb`. `--css tailwind` adds the `tailwindcss-ruby` gem and an `application.css` with `@import "tailwindcss"`. Without the option, the CSS is the plain global one.

## Folders and namespaces

A page is an endpoint: a `Boto::PageEndpoint` in `endpoints/`, with the route, the params, the `authorize`, the states and the actions. The view is only its template, in `views/`. The chain is repository -> operation -> endpoint -> view: the repository reads the data, the operation holds the rules, the endpoint loads them and runs the actions, and the template draws the result. Nothing in `views/` is Ruby.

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

- Each page is a `Boto::PageEndpoint` in `endpoints/`, in the same folder and namespace as the JSON endpoints: `endpoints/orders/index.rb` becomes `Painel::Orders::Index`. Its template is the file with the same path in `views/`, with `.html.erb` instead of `.rb`: `views/orders/index.html.erb`. The scoped `.css` goes in `views/` too, beside the template.
- `views/` holds only templates (`.html.erb`) and styles (`.css`). A `.rb` in it stops the boot with `Boto::ViewsLayoutError`, which lists the `git mv` to run for each file.
- A page without a template stops the boot, and a template that no page renders gets a warning in `boto check`.
- The components are in `components/`, under `Painel::Components`, and their template and style are in `views/_components/`. A component never becomes a page.
- The `_layouts/` folder holds the layouts. A component never has a route.
- A component and a page folder with the same name do not collide: each one has its own namespace.

## The page

A page is a subclass of `Boto::PageEndpoint`, with a route, params and states. The `boto add web` template ships a counter:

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

- **Route and params:** `get`, `post`, `put`, `patch`, `delete` and `query`, with `param`, as in the endpoint.
- **`mount`:** runs once on the server, at the first render, and loads the data from the params. A `not_found` raises the same error as in the endpoint.
- **`title`:** a page can define the `title` method, which goes to the `<title>` of the layout. Without it, the title is the project's name.
- **`layout`:** `layout :name` picks the layout from `_layouts/` (the default is `application`); `layout false` renders without a layout.

## Request, session and cookies

A page reads the browser's request, as an endpoint does:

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

- **`request`:** a `Rack::Request`, with `request.cookies`, `request.get_header` and `request.session` (the session of `:sessions`, when the plugin is on).
- **`principal`:** what `:auth` authenticated, or `nil`.
- **`env`:** the Rack env of the request.
- **`set_cookie(name, value, **options)` and `delete_cookie(name, **options)`:** the response carries the `set-cookie`. The options are those of `Rack::Utils.set_cookie_header` (`max_age:`, `expires:`, `path:`, `domain:`, `same_site:`, `http_only:`, `secure:`), and the defaults are `http_only: true`, `same_site: :lax`, `path: "/"` and `secure:` on HTTPS. The session cookie of `:sessions` is refused.

The request is always the current one: the page's `GET` in the first `mount`, and the `POST <base>/_boto/web` in actions, refreshes and server blocks. Both come from the same browser, with the same cookies, through the page's plugins.

Components have no request: what a component needs to know about the user comes as an input from the page. A `param` or `state` named `env` is refused.

## Components

A component has a `selector`, which is the name of the tag the parent uses. An `input` is the value the parent passes:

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

When the parent changes `label` in the browser, the child re-renders at once and the server receives a refresh with the new input. The child never assigns to the parent's state: it only receives the input.

A child can also appear in a row the browser rendered, such as an `each` that gets one more item. Its tag arrives empty, with no snapshot: the runtime asks the server for it (the server checks the class against the templates and coerces the inputs), fills the tag with the child's HTML and mounts it.

| Piece | Page | Component | What it is for |
|---|---|---|---|
| `get`, `post`... and `param` | yes | no | route and params, as in the endpoint |
| `layout` | yes | no | the layout from `_layouts/` |
| `request`, `principal`, `set_cookie` | yes | no | the browser's request and cookies |
| `selector "boto-cart"` | no | yes | the name of the component's tag |
| `input :name, Type` | no | yes | value the parent passes, typed |
| `state :name, Type, default:` | yes | yes | reactive state, in the browser and on the server |
| `computed def` | yes | yes | derived value, in Ruby |
| `action def` | yes | yes | what runs on the server |
| `arg :name, Type` | yes | yes | type of an argument of the action right below |
| `emit :event, **data` | no | yes | tells the parent an event happened |
| `def mount` / `def refresh` | yes | yes | initial load (and the reload) on the server |
| `subscribe { "channel" }` | yes | yes | live updates |

## State, actions and computed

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

- **`state`:** the value lives in the browser and goes to the server with each action. A value the browser changed reaches the action as untrusted input, already coerced by the type. The types are those of `Boto::Schema`, with the same options (`required:`, `max:`, `min:`...).
- **`readonly: true`:** marks what only the server changes. The browser cannot change it, and the snapshot signature checks this.
- **`action def`:** only the methods marked with `action` can be called by the browser. The response carries only the states that changed and the events emitted.
- **`arg`:** each keyword of the action declares its type on an `arg` line right above it, as the `param` above `call`. An invalid value gets a `422` before the action runs.
- **`computed def`:** a normal method, read in the template as a value. If its body fits the subset that becomes JavaScript (see the next section), it is recalculated in the browser. If not, it runs on the server.

## The template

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
- **Who changes what:** on the left of `=`, the name is always a state of the owner of the template. The parent never assigns to the child's state: it passes an `[input]`.
- **`emit`:** the child tells the parent with an event, and the parent reacts with `(event)`. With `**event`, the event's data goes through as it is, and the parent's action handles it as untrusted input:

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

### What reacts in the browser

The compiler reads the template and the body of the `computed def` methods and decides, block by block, from the type of each expression. What it can type from start to end goes to the browser; the rest stays on the server.

- **In the browser:** states, inputs, params and the fields declared in the schemas (`item.name`); literals, comparisons, `&&`, `||`, `!`, arithmetic, ternary and interpolation; `nil?`, `empty?`, `any?`, `all?`, `none?`, `size`, `length`, `count`, `first`, `last`, `sum`, `map`, `select`/`filter`, `reject`, `find` and `sort_by`; `strip`, `upcase`, `downcase`, `start_with?`, `end_with?` and `to_s`; decimals with `+`, `-`, `*` and comparisons (no `/`); and the client helpers.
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

## Layouts and `boto_head`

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

- `boto_head` writes the runtime's CSS, the project's CSS (`application.css`), the `<meta name="csrf-token">` when the project has `:csrf`, and the boot script. Without it in the `<head>`, the page does not start the runtime.
- `yield` is the template of the page or the component. Use `<%==` for `boto_head` and `yield`, because their HTML already comes ready.

## Animations and lists

- **Enter and leave:** `animate.enter="class"` and `animate.leave="class"`. The value is a list of classes, so a ready-made animation or Tailwind classes both work. The runtime waits for the transition to end before removing the element, including when the server is the one removing it.
- **Ready-made:** `fade-in`, `fade-out`, `slide-in`, `slide-out`, `scale-in`, `scale-out` and `shake`, in the CSS that ships with the gem.
- **Lists:** with `[track]`, inserting, removing and reordering animate on their own (FLIP).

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

### JavaScript hooks

For a JavaScript library, the element takes `hook="name"`, and the module lives at `src/assets/hooks/name.js`. The module exports `mounted`, `updated` and `removed`, each receiving the element. The morph does not touch what is inside that element.

```js
// src/assets/hooks/tally.js
export function mounted(el) { /* attach the library to el */ }
export function updated(el) { /* el was redrawn by the morph */ }
```

The hook name accepts only lowercase letters, digits, `_` and `-`.

## Styles

- **Scoped style:** a `.css` next to a view or a component (`cart.css` next to `cart.html.erb`) applies only to it. The compiler adds a scope attribute to the HTML and to the selectors.
- **Global style:** `src/assets/application.css`, loaded by `boto_head`.

## Tailwind

With `--css tailwind`, `application.css` starts with:

```css
@import "tailwindcss";
@source "../views";
@source "../helpers";
```
{: data-file="apps/painel/src/assets/application.css" }

- **Classes written out in full:** the Tailwind scanner only finds the classes written whole in the template (`class`, `[class.x]`, the keys of `[class]` and `animate.enter`). A class built by interpolation, such as `"bg-<%= cor %>-500"`, is not found. `boto check` warns when it sees one.
- **The compiled CSS** comes from the `tailwindcss-ruby` gem and, outside `development`, is minified.

## Navigation

An `<a href>` to a view of the same project changes the page without reloading: the runtime fetches the HTML, swaps the `<body>` and updates the history. To force the usual navigation, use `data-reload` on the link. Links with `download` also take the normal path.

## Live updates

A page subscribes to a channel with `subscribe`, and an operation publishes on it with `publish` (the `:pubsub` plugin must be in `config/plugins.rb`):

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

- **The event only signals:** the message does not go into the state. On arrival, the server runs `mount` again with the signed params and returns only the states that changed. A component with `subscribe` does the same with its own `refresh`.
- **`def refresh`:** replaces `mount` on the reload, when the initial load is heavy and the update can be smaller.
- **States that `mount` does not assign** (an open menu, the text the user is typing) stay as they are.
- **Without `:pubsub`:** the page never receives anything; `boto check` warns.

## Telemetry

With `plugin.use :telemetry` in `config/plugins.rb` (and the `boto-rb-telemetry` gem in the project's Gemfile), the management UI's monitor shows one row per page and one per action (`POST /_boto/web/components/buy_button#buy`), and the Services tab lists the pages with the `page` badge. The template does not turn the plugin on. See [Telemetry]({{ '/guide/telemetry/' | relative_url }}).

## Tests

Views and components are tested in Ruby, without a browser. `build` assembles the component with its inputs and runs `mount`; the actions are plain methods and can be called directly:

```ruby
cart = Shop::Components::Cart.build
cart.add(id: 1)
assert_equal 1, cart.items.size
```

`Boto::Component.render` returns the HTML of the template, as the page renders it, with no app or server (the snapshots of the children are signed with a throwaway key):

```ruby
page = Painel::Home::Index.build
page.bump(by: 2)
assert_includes Boto::Component.render(page), "Count: 2"
```

A page that reads the request gets one with `env:`; without it, the request is empty:

```ruby
env = Rack::MockRequest.env_for("/preferences", "HTTP_COOKIE" => "currency=USD")
page = Shop::Preferences::Show.build(env:)
assert_equal "USD", page.currency
```

A page is tested through the Rack stack, as the template generates:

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

`boto g view` generates the test with a deliberate `flunk`: it fails until you write the assertion. `--skip-tests` does not generate the file.

## Generating views and components

```bash
boto g view painel orders/show        # infers GET /orders/:id from the action
boto g view painel orders/create      # infers POST /orders
boto g component painel cart          # src/components/cart.rb, src/views/_components/cart.html.erb and the test
```

The generators only work in `web` projects. `boto g view` writes the page in `endpoints/` and its template in `views/`; `boto g endpoint` still writes a JSON endpoint, also in a web project. The component is generated with the `boto-cart` tag, in the format of the `selector`.

## Security

- **Signed snapshot:** each page and each action response carries a snapshot signed with HMAC-SHA256. It holds the class, the params, the `readonly` states and the path of the components. A tampered snapshot gets a `400` and nothing runs.
- **Validity:** the snapshot expires in 12 hours by default. Each response brings a new snapshot, so a page in use never expires. An expired snapshot gets a `400` with the reason `expired`: the runtime fetches the page again and repeats the action once. If it fails again, the error shows like any action's error. The period is configurable with `app.web snapshot_ttl:` (see [Configuration]({{ '/reference/configuration/' | relative_url }})).
- **Key:** the key comes from `BOTO_SECRET_KEY` (see [Environment variables]({{ '/reference/environment/' | relative_url }})). Outside `development`, the project does not start without it, and `boto deploy` refuses a web project without the key. In `development`, `boto run` generates one and writes it to the project's `.env.development.local`, which stays out of git, so restarting the server does not invalidate the open pages. Each use (snapshot, sessions) has its own subkey, derived with HKDF.
- **State is visible:** it goes to the browser. Never keep a secret in a `state`. `boto check` warns about states with names such as `password`, `token` and `secret`.
- **Session in a state:** what a page copies from `request.session` or from an `http_only` cookie into a `state` becomes visible in the browser. Keep it in `request.session`, which is encrypted.
- **Browser input:** states changed by the client, action arguments (`arg`) and child inputs are coerced by their types, with a `422` when invalid. `readonly` changes only on the server, and only `action def` can be called.
- **Plugins:** `:sessions` keeps the session in a signed and encrypted cookie, `:csrf` requires the token on each action, and `:secure_headers` sets the security headers. All three are in [Plugins]({{ '/reference/plugins/' | relative_url }}). `:csrf` covers the actions of the view, which go through the view's own stack.

## Warnings from `boto check`

`boto check` points out, without failing, these cases:

- a page without a route;
- a template in `views/` that no page renders;
- a read that falls to the server, with file and line;
- a `client def` outside the subset;
- a Tailwind class built by interpolation;
- a state with the name of a secret;
- a page that uses `subscribe` in a project without `:pubsub`.
