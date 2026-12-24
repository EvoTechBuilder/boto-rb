---
title: Views and components
parent: Guide
lang: en
permalink: /guide/views/
nav_order: 17
---

# Views and components

A page is an endpoint plus a view. The endpoint is a `Boto::Endpoint` in `endpoints/`, the same kind as a JSON endpoint: it has the route, the params and the data the page shows. The view is a `Boto::View` in `views/`, next to its template: it mounts what the endpoint returns, keeps the reactive state and runs the actions on the server. What the template can read in the browser becomes JavaScript and reacts without a request; the rest runs on the server.

Components are reusable pieces of a screen. They have the same reactive state and actions, but no route: they receive data through props or from an endpoint of their own (`source`). This page covers the folders of a web project, the endpoint and the view of a page, the components and their four roles, the browser objects (stores, cookies, `browser` and `event`), the rule that keeps the view away from the business code, the template, the helpers, the animations, the styles, the live updates, the tests and the security.

The [store example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/store) has a `storefront` web project: a products page with a buy button that places the order without a reload. The [kitchen example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/kitchen) is a whole solution in this template: a waiter's order page and a kitchen board that update live, with components in the layout.

## Creating a web project

```bash
boto add web painel
boto add web painel --css tailwind
```

The `web` template generates a `home` page with a counter: the `home` endpoint, the `home` view with its template, a layout and the security plugins in `config/plugins.rb`. `--css tailwind` adds the `tailwindcss-ruby` gem and an `application.css` with `@import "tailwindcss"`. Without the option, the CSS is the plain global one.

## The chain: endpoint, view and template

A page reads data through its endpoint, and nothing else:

```text
view (views/)                ---call_endpoint, reload--->  endpoint (endpoints/)
component (components/)      ---source, call_endpoint--->  endpoint (endpoints/)
endpoint (endpoints/)        ---operation (writes)------>  operation (operations/)  <--> repository <--> database
operation                    ---publish----------------->  subscribe: the view runs its endpoint again
```

- **The view only sees what its endpoint returns.** The endpoint's `call` returns the data, already serialized by its `returns`, and the view's `mount` receives that value. The view never holds an operation, a repository or a model.
- **The endpoint can read the repository directly.** A `GET` that only lists data needs no operation. Business rules and writes go through an operation.
- **One page, one endpoint.** A page with data from several sources does not join endpoints in the view: its endpoint calls the operations and returns everything together, in one request. Inside an endpoint, `concurrently` runs the independent calls in parallel.
- **Data shared by every page** (the signed-in user in the layout) comes from a component with its own endpoint (`source`), not repeated in the return of each page.
- **Live updates:** a `publish` only signals the view. The data does not travel with the signal: the view runs its endpoint again, with its `:auth` and `authorize`.

Each layer is checked at boot and by `boto check`. See [The rule is checked](#the-rule-is-checked).

## Folders and namespaces

```
apps/painel/src/
├── endpoints/
│   ├── orders/
│   │   └── index.rb            # Painel::Orders::Index, the endpoint of the page (Boto::Endpoint)
│   └── home/
│       └── index.rb
├── views/
│   ├── orders/
│   │   ├── index.rb            # Painel::Views::Orders::Index, the view (Boto::View)
│   │   ├── index.html.erb      # the template of the page
│   │   └── index.css           # optional: style only for this page
│   ├── home/
│   │   ├── index.rb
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

- Each page is two files with the same path in two folders. `endpoints/orders/index.rb` is the endpoint (`Painel::Orders::Index`), and `views/orders/index.rb` is the view (`Painel::Views::Orders::Index`). The template is `views/orders/index.html.erb`, and the scoped `.css` goes beside it.
- The boot refuses a view without its endpoint, a view without its template, and a view under a version folder (`endpoints/vN/`): the endpoint is the one that mirrors the view, and it is the one that has the route.
- The components are in `components/`, under `Painel::Components`, and their template and style are in `views/_components/`. A component never becomes a page and never has a route.
- The `_layouts/` folder holds the layouts.
- A component and a page folder with the same name do not collide: each one has its own namespace.

## The endpoint of a page

The endpoint is an ordinary endpoint: route, params, `returns` and `call`. The `home` page of the `web` template:

```ruby
# frozen_string_literal: true

class Painel::Home::Index < Boto::Endpoint
  get "/"
  returns Painel::CounterSchema

  def call = { count: 0 }
end
```
{: data-file="apps/painel/src/endpoints/home/index.rb" }

The page also reads the request, as an endpoint does. The currency is a cookie the endpoint declares, and the view writes it from its action (see the next section):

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

- **`principal` and `authorize`:** the endpoint has them as in any endpoint. The view has no `principal`: who the user is and what he can see come in the return of the endpoint.
- **Cookies:** `cookie :name` declares a cookie the endpoint reads, and `get_cookie` reads it. The cookie options of `sets_cookie` and `set_cookie` on the endpoint are those of [the endpoint's cookies]({{ '/guide/endpoints/' | relative_url }}).
- **Errors:** a `not_found`, an `unauthorized` or any error of the endpoint on the GET shows the error page, and the view does not run.

## The view

The view mounts the return of the endpoint and holds the state of the page. The `home` view of the `web` template:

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

- **`mount(value)`:** runs on the server at the first render and at each `reload`, with the value that the endpoint's `call` returned, serialized by its `returns`: a Hash or an Array of Hashes, with Symbol keys, never the model object.
- **Route and params:** the view has no route of its own. The route and the params are the endpoint's, and the view's params are the endpoint's params too.
- **`title`:** a view can define the `title` method, which goes to the `<title>` of the layout. Without it, the title is the project's name.
- **`layout`:** `layout :name` picks the layout from `_layouts/` (the default is `application`); `layout false` renders without a layout.
- **`call_endpoint` in `mount` is refused:** the data comes from the view's endpoint, through `mount`.

### Actions

An action changes the state or calls endpoints. It does not reach the operations or the repositories:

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

- **`call_endpoint(Endpoint, **params)`:** runs an endpoint of the same project, in the same process, with the plugins of the endpoint (`:auth`, `authorize`, `rate_limit`) and the principal of the request, and answers its serialized return. The endpoint must belong to the app: a class that is not one of its endpoints is refused. An endpoint with `events` (SSE) is refused too. Any verb can be called, as the action alters data.
- **`Boto::View::EndpointError`:** an error of the endpoint (a 422, a 403, a 404) reaches the action as this exception, with `status` and `messages`. The action shows the messages in the state and the page stays on screen. In the example, the 422 of the cart is in `messages`.
- **`reload`:** runs the endpoint of the page again with the params it has, and mounts its new return. An action that changes data and must show the new list calls `reload` after its `call_endpoint`.
- **`refresh`:** the same as `reload` in a view.
- **`browser`:** the commands of the action run in the browser, after the states of the response (see the section on browser objects).

## Components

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
| `cookies`, `set_cookie`, `delete_cookie` | yes | yes | the browser's cookies (see below) |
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

### The four roles of a component

A component has one of four roles, and the rule is the same in all of them: data from the server reaches a component only through an endpoint.

1. **Presentation only.** It receives `prop`s and draws them, with no endpoint and no action. Most components are this: the `shop-badge` above.
2. **Local state and actions that write.** The text the user types is the component's state, and it goes nowhere until it is sent. The action calls `call_endpoint` with the endpoint that writes the data, so the endpoint's `:auth`, `authorize` and schema apply. A `422` comes back as `Boto::View::EndpointError`, and the component shows its messages without leaving the screen. On success it tells the parent with `emit`. The component knows only the endpoint, not the operations behind it. The `call_endpoint` of a component is the same one shown in the view example above.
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

### Browser objects

A view and a component can keep state in the browser and read the browser's data. Both run on the server, and the code the compiler sends to the browser keeps the same rules.

**State kept in the browser.** A `state` with `store:` survives a reload of the page, with no endpoint:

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

- **`store: :local` and `store: :session`:** the server renders with the `default`. At the mount, the runtime reads the saved value from `localStorage` or `sessionStorage`, applies it and sends it with the next actions, as a `[(model)]`. Every change of the state is saved back. The key is `boto:<class>:<state>`, for example `boto:ModuleStoresSidebar:open`.
- **`store: :cookie`:** the server reads the cookie on the GET and renders with it, so the page never flashes the wrong theme. The type must be `String`, `Integer`, `Float` or `Boolean`. The cookie is named `boto_<class in snake case>_<state>`, or the name given with `cookie:` (`cookie: :kitchen_theme`), for a layout to read it; it is written by the browser, so it is not `HttpOnly`: `path=/`, `SameSite=Lax`, `Secure` on HTTPS and one year of validity. The server writes it with the same attributes when an action changes the state.
- **A value from the browser is untrusted input:** it goes through the type of the `state` (and `min:`, `max:`, `values:`); a value that does not convert goes back to the `default`, with no error.

**Cookies.** `cookies[:name]` reads a cookie. On the server it reads the cookies of the request; in the browser, the ones that are not `HttpOnly`. `set_cookie` and `delete_cookie` in an action write them into the response, with the defaults of the endpoint's cookies (`http_only: true`, `same_site: :lax`, and `secure` outside development). The session cookie of `:sessions` is refused, as in an endpoint:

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

**`browser`.** The browser of the request: where the page is, and the commands that the action's response takes to the browser:

| Call | What it does |
|---|---|
| `browser.location` | the page's `path` and `query` (a Hash), or `nil` without a location |
| `browser.language`, `browser.time_zone` | the browser's language and time zone (in the GET, the language comes from `Accept-Language`) |
| `browser.navigate(path)`, `browser.replace(path)` | changes the page, with or without a history entry; only paths of the same site (starting with `/`, not `//`) |
| `browser.back` | goes back in the history |
| `browser.copy(text)` | copies to the clipboard |
| `browser.focus(selector)`, `browser.scroll_to(selector)` | focus and scroll to an element of the template |

Only an action may send commands: `navigate`, `replace`, `back`, `copy`, `focus` and `scroll_to` in a `mount` or in a `refresh` raise an error, because they only read the browser there. The commands run in the browser after the states of the response, in the order the action called them. In the fixture above, `action def visit(path:) = browser.navigate(path)` is an action that changes the page.

**The `event` in the action.** Besides the arguments the tag passes, an action can receive the event that triggered it, by declaring an `event` parameter. The tag only says which action to call; what the action needs to know about the click, the key or the field comes from `event`, whatever the tag is. The `note` action of the products view above reads the id of the clicked element:

```ruby
action def note(event) = self.clicked = event.target.id
```

An element with `data-id="3"` arrives as `event.target.data[:id]`, a String. The `event` also works with the tag's arguments: an action declares `event` as its first positional parameter, and its keyword arguments are the tag's.

- **How it arrives:** the runtime sees which actions declare `event` in the compiled module, and sends the event only for those. An action without `event` gets the same envelope as before, with no extra bytes.
- **What it has:** a frozen `Boto::View::Event`, built from the DOM `Event`, with only serializable fields:

| Field | Where it comes from |
|---|---|
| `type` | `"click"`, `"keydown"`, `"change"`... |
| `value`, `checked` | the field that fired the event |
| `key`, `ctrl`, `shift`, `alt`, `meta` | the keyboard (and the modifier keys in a click) |
| `x`, `y`, `button` | the mouse |
| `target.id`, `target.name`, `target.tag`, `target.data` | the element: id, name, tag and its `data-*` attributes (a Hash with Symbol keys in snake case, so `data-item-id` becomes `data[:item_id]`) |

- **Untrusted input:** everything in the `event` comes from the browser, as Strings and booleans. The action converts what it uses (`Integer(...)`), and nothing in it decides permission: an endpoint called with `call_endpoint` checks again. `target.data` only has the `data-*` attributes of the element itself, up to a size limit (the whole envelope has a limit too).
- **In the browser:** the `event` of a template expression (`(input)="query = event.value"`) gets the same fields, for the subset the compiler sends to the browser.
- **In tests:** `Boto::View::Event.from(...)` builds an event from a Hash with the names the browser sends. The test calls the action directly with it:

  ```ruby
  event = Boto::View::Event.from("type" => "click", "target" => { "id" => "row-3", "data" => { "id" => "3" } })
  assert_equal "3", event.target.data[:id]
  ```

  For an API of the browser that the table does not cover, the way is a hook in `src/assets/hooks/`, as before.

### Content in a component's tag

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

## The rule is checked

A view and a component read their data through their endpoint, never through the operations, repositories or models of their project or its refs.

- **`boto check` fails** with a view or a component that uses an operation, a repository, a model or a constant of those folders. The check reads the file with Prism and points to the file and line of each use, and the message says to read through the endpoint (`call_endpoint`, or `source` in a component).
- **In development and test,** the boot runs the same analysis and raises `Boto::View::LayerError` with each use and the right path, before the code runs. It is a static check of the files, not a check at the call. In production it does not run.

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
- **Who changes what:** on the left of `=`, the name is always a state of the owner of the template. The parent never assigns to the child's state: it passes a `[prop]`.
- **`emit`:** the child tells the parent with an event, and the parent reacts with `(event)`. With `**event`, the event's data goes through as it is, and the parent's action handles it as untrusted input.

### What reacts in the browser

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

### Components in the layout

A component's selector in a layout renders the component on the server, with its own snapshot, as in a view's template. The `kitchen` puts the signed-in user and the theme in the header of every page:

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


- **Inputs** are literal attributes in double quotes (`title="Kitchen"`); the boot refuses ERB in them. The component does not read the view's state, which stays inside the `yield`.
- **Actions, `source` and `subscribe`** go through the stack of the page's mirrored endpoint, with its `:auth`, `:csrf` and `authorize`. A component that `source` reads from an endpoint with `:auth` cannot be in the login's layout: the login uses another layout (`layout :bare` in the view).
- **`cookies[:name]`** reads a cookie of the request, and the session cookie of `:sessions` is refused. With the `cookie:` of a `store: :cookie` state, `<html data-theme>` already comes with the theme in the HTML, so the page does not flash.
- **`csrf_token`** is the masked token of the request, the same one as the `<meta>`.
- **Navigation:** when the runtime opens another page, the layout's components come back with the snapshots of the new page.

The theme writes the cookie; a hook copies the value to `<html>` when the component redraws:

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

### JavaScript hooks

For a JavaScript library, the element takes `hook="name"`, and the module lives at `src/assets/hooks/name.js`. The module exports `mounted`, `updated` and `removed`, each receiving the element. The morph does not touch what is inside that element.

```js
// src/assets/hooks/tally.js
export function mounted(el) { /* attach the library to el */ }
export function updated(el) { /* el was redrawn by the morph */ }
```

The hook name accepts only lowercase letters, digits, `_` and `-`; a UI kit's hook adds the kit in front (`acme/autosize`, see [UI kits](#ui-kits)).

## Styles

- **Scoped style:** a `.css` next to a view or a component (`cart.css` next to `cart.html.erb`) applies only to it. The compiler adds a scope attribute to the HTML and to the selectors.
- **Global style:** `src/assets/application.css`, loaded by `boto_head`.

## Images and fonts

Images, icons and fonts go at the top of `src/assets/`, next to `application.css`, and are served at `GET /boto-web/assets/<name>`. The layout writes their URL with `asset_path`:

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

- **The URL:** `asset_path("logo.svg")` writes `/boto-web/assets/logo.svg?v=<digest>`, with the gateway prefix in front when there is one (`/storefront/boto-web/assets/logo.svg?v=...`). The `v` is the start of the SHA-256 of the file: a request with it gets `Cache-Control: public, max-age=31536000, immutable`, any other gets `no-cache`. A changed file gets a new `v`.
- **Only in the layout:** the layout is the template that knows the request (the gateway prefix, like `boto_head`). In a view or a component, use the CSS: `url("assets/logo.svg")` in `application.css` resolves to the same route.
- **Which files:** lowercase names with letters, digits, `_` and `-`, ending in `svg`, `png`, `jpg`, `jpeg`, `gif`, `webp`, `avif`, `ico` or `woff2`. Subfolders are not served (`hooks/` has its own route), and any other file answers 404.
- **Read at boot:** the files are read once and served from memory; in development a changed or new file shows without a restart. A file above 2 MiB stops the boot.
- **Missing name:** `asset_path` with a name that is not served raises `Boto::Web::MissingAssetError`.
- **Security:** every response carries `X-Content-Type-Options: nosniff`, and an SVG also carries `Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; sandbox`, so an SVG opened on its own runs no script.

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

## Forms

A view builds a form from the `body` of an endpoint (proposal 0069). `form :dish, Endpoint` reads the body's schema at boot, and each scalar field of its first level becomes a state of the view, with the type and the constraints of the field and `required: false`. Each field also gets a `<field>_error` state, and the form gets `dish_errors` for the errors that belong to no field of the form. Lists and nested schemas stay out: the view passes them in the `submit`.

```ruby
class DishSchema < Boto::Schema
  field :name, String, max: 40
  field :quantity, Integer, min: 1
  field :price, BigDecimal, precision: 6, scale: 2, required: false
  field :vegan, Boto::Boolean, required: false
  field :category, String
end

class Shop::Views::Dishes::New < Boto::View
  CATEGORIES = { "main" => "Main course", "dessert" => "Dessert" }.freeze

  form :dish, Shop::Dishes::Create # post "/dishes", body DishSchema

  action def save
    dish = submit(:dish) # nil on a 422
    return unless dish

    browser.navigate("/dishes")
  end
end
```

- **`submit(:dish, **extra)`** clears the errors, sends the fields (and `extra`) as the body with `call_endpoint` and answers the endpoint's return. On a 422 it puts the first message of each field in its `<field>_error`, the other messages in `dish_errors` with their path first (`items[0].quantity must be >= 1`), focuses the first invalid field and answers `nil`. Other errors go up as a `Boto::View::EndpointError`.
- **`reset(:dish)`** empties the fields and clears the errors.
- **`EndpointError#errors`** groups the messages of a 422 by param, for a view that calls `call_endpoint` itself.
- **Refused at boot:** an endpoint with no `body`, a `GET` or `QUERY` endpoint, and a field named like a secret (`password`, `token`, `secret`...): the states go in the snapshot, which is signed but not encrypted.

The template writes the form with helpers. They are rewritten at boot into plain HTML with `[(model)]`, so a field updates what reads it at each key, with no trip to the server:

```erb
<%= form :dish, submit: :save, class: "space-y-5" do |f| %>
  <%= f.errors %>
  <%= f.label :name, "Name" %>
  <%= f.input :name %>
  <%= f.error :name %>
  <%= f.input :quantity %>
  <%= f.input :price %>
  <%= f.checkbox :vegan, "Vegetarian" %>
  <%= f.select :category, CATEGORIES, prompt: "Pick one" %>
  <%= f.submit "Save" %>
<% end %>
<p><%= name %></p>
```

| Helper | What it writes |
|---|---|
| `form :dish, submit: :save` | `<form method="post">` that runs the action, with the `authenticity_token` field |
| `f.input :c`, `f.textarea :c` | the field with `name`, `id="dish_c"`, `[(model)]`, `aria-invalid` and `aria-describedby` |
| `f.checkbox :c, "Label"` | the checkbox inside its label, never `required` |
| `f.select :c, CONSTANT, prompt:` | the options of a Hash, of pairs or of values; with a state, `value:` and `label:` name the item's fields |
| `f.label :c, "Text"`, `f.error :c`, `f.errors` | the label, the field's message (hidden while there is none) and the list of the form's errors |
| `f.submit "Text"` | the submit button |

- **From the schema:** `required` for a required field; `type` from the field's type (`number` for `Integer` and `BigDecimal`, `checkbox`, `date`, `datetime-local`, `text`); `min`/`max`, `minlength`/`maxlength`, `pattern`, and `step` from the scale (`0.01` with `scale: 2`). An attribute you pass wins; `required: false` drops it.
- **Arguments:** literals, constants and names of states only, read at boot. Anything else, a field the form does not have, `f.*` out of the form and a form inside another stop the boot with the file and the line.
- **A component in place of a field:** `f.input :name, as: "boto-text-field"` (also `f.textarea`, `f.select` and `f.checkbox`) writes the component's tag, bound to the field's state with `[(model)]` (the component needs a `model`). It passes, as props, only what the component declares among `name`, `id`, `type`, `required`, `min`, `max`, `minlength`, `maxlength`, `step`, `pattern`, `options` and `error` (bound to `<field>_error`). `f.submit "Save", as: "boto-button"` puts the text as the component's content. A selector that is not a component, a component with no `model`, or a submit component with no `<%= content %>` stops the boot.
- **Without JavaScript:** the helpers' form needs the runtime. For a post that works without it, write the `<form>` by hand (below).

## Navigation

An `<a href>` to a view of the same project changes the page without reloading: the runtime fetches the HTML, swaps the `<body>` and updates the history. To force the usual navigation, use `data-reload` on the link. Links with `download` also take the normal path.

### Forms without JavaScript

A `<form method="post">` works without the runtime: post, redirect and get. The endpoint that receives it has `body Schema, form: true` and `redirects` (see [HTML forms]({{ '/guide/endpoints/' | relative_url }}#html-forms)): it answers `303` and the browser opens the next page with a `GET`. The `:csrf` token goes in a hidden `authenticity_token` field, with `csrf_token`, in any template (view, component or layout). The logout of the `kitchen`'s header:

```erb
<p class="text-sm" data-test="current-user"><%= me.email %> · <% if me.role == "cook" %>cozinheiro<% else %>garçom<% end %></p>
<form method="post" action="/logout">
  <input type="hidden" name="authenticity_token" [attr.value]="csrf_token">
  <button type="submit" class="rounded border px-3 py-1 text-sm">Sair</button>
</form>
```
{: data-file="examples/kitchen/apps/kitchen/src/views/_components/current_user.html.erb" }

## UI kits

A UI kit is a gem with components, templates, hooks and CSS, written as in a web project. A project uses it by declaring the gem in its own `Gemfile` and running `boto bundle`; the kit's components then work in the project's templates by their tags. The kit is active only in the project that declares the gem, even in `boto run`, where the whole solution shares one process, and the `boto deploy` image takes only the project's gems:

```ruby
gem "boto-ui-acme"
```
{: data-file="apps/painel/Gemfile" }

```erb
<ui-button variant="outline" (click)="cancel">Cancel</ui-button>
```
{: data-file="apps/painel/src/views/orders/index.html.erb" }

- **The tag:** the kit's `selector` with the kit's prefix in front, when it declares one (`Boto::Web::UI.define :acme, prefix: "ui"`): the `button` selector is `<ui-button>`. Without a prefix, the selector is the tag.
- **Hooks:** a kit's hook is named with the kit in front, `hook="acme/autosize"`, and the module is served at `/boto-web/hooks/acme/autosize.js`. The file is `src/assets/hooks/autosize.js` in the gem. The project's own hooks keep their plain names.
- **CSS:** the kit's `application.css` goes into the project's CSS. Without Tailwind it comes first, so the project's rules override it; with Tailwind it comes after `@import "tailwindcss"`, and the kit's folder is scanned as a `@source`. A kit that uses Tailwind classes in a project without `tailwindcss-ruby` stops the boot, with the way to add it.
- **Collision:** two components with the same tag, from two kits or from a kit and the project, stop the boot with both classes and both gems named. `boto check` shows the kits of each web project in one line (`ui kits: acme (boto-ui-acme, prefix ui)`) and fails on a collision.

### The official kit

The `boto-rb-ui` gem is the official kit: the kit `:core`, with the prefix `ui`. Declare it in the project's `Gemfile` and run `boto bundle`. Its CSS joins the project's CSS and the `ui-dialog` works in the templates, with no configuration. The gem depends on `boto-rb-web`, which a web project already declares:

```ruby
gem "boto-rb-ui"
```
{: data-file="apps/painel/Gemfile" }

Most of the kit is classes, not components, because each component is a root with state and its own snapshot, which is the right price for a dialog and the wrong one for a button. The classes go on the native elements, work in the view, the component, the layout and the form helpers, take `(click)`, `[disabled]` and `aria-*` like any tag, and cost nothing per request:

| Class | Element | `data-variant` |
| --- | --- | --- |
| `ui-button` | `<button>` or `<a>` | `outline`, `ghost`, `destructive`; `data-size="sm"` |
| `ui-badge` | `<span>` | `outline`, `destructive` |
| `ui-alert` | `<div>` | `destructive` |
| `ui-card` | any block | |
| `ui-table` | `<table>` | |
| `ui-field` | a block with a label, a field and an error | |
| `ui-input` | `<input>`, `<textarea>`, `<select>` | |

Without a `data-variant`, the default look applies. The `ui-input` takes the error border from the `aria-invalid` that `f.input` already writes, and the `f.error` gets its color inside the `ui-field`:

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

`ui-dialog` is the only component, because it is the only one with behavior:

```erb
<button type="button" class="ui-button" (click)="confirming = true">Excluir</button>

<ui-dialog [(model)]="confirming" title="Excluir o prato?">
  <p>Isso não pode ser desfeito.</p>
  <button type="button" class="ui-button" data-variant="destructive" (click)="destroy">Excluir</button>
</ui-dialog>
```
{: data-file="apps/painel/src/views/orders/index.html.erb" }

- **`[(model)]`** binds the dialog to a state of the view: `true` opens it, `false` closes it, and Esc writes `false`.
- **`title`** is the visible title and the accessible name.
- It is the native `<dialog>` opened with `showModal()`, so the browser keeps the focus inside it, gives the focus back when it closes, and handles Esc and the inert background.

The colors and the radius are tokens, so a project changes the look in its own CSS:

```css
:root {
  --ui-primary: #0f766e;
  --ui-radius: 0.25rem;
}
```
{: data-file="apps/painel/src/assets/application.css" }

- **Tokens:** `--ui-background`, `--ui-foreground`, `--ui-muted-foreground` (secondary text), `--ui-border`, `--ui-primary`, `--ui-primary-foreground`, `--ui-destructive`, `--ui-destructive-foreground` and `--ui-radius`.
- **Dark theme:** with `<html data-theme="dark">`. A token changed in `:root` applies to both themes; to give the dark theme another value, change the token in `[data-theme="dark"]` too.
- **The project always wins:** the kit's rules sit in `@layer components`. The project's CSS outside a layer overrides them, and with Tailwind the utilities override them too.

### Fields grouped with a kit

A kit can group form fields the way the `Field` of shadcn/ui does: its components only have `content`, and the `f.*` helpers go inside them. The label and the error stay with the helpers, because the `aria-describedby` of `f.input` points to the `id` that `f.error` creates:

```erb
<%= form :dish, submit: :save do |f| %>
  <ui-field-set legend="Dish">
    <ui-field description="In reais">
      <%= f.label :price, "Price" %>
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
/* the invalid state comes from the aria-invalid that f.input writes */
.field:has([aria-invalid="true"]) { color: var(--destructive); }
```
{: data-file="boto-ui-acme/lib/boto/ui/acme/src/views/_components/field.css" }

- **The `f.*` helpers inside a component's content work:** the form is rewritten before the compile, and the content belongs to the view.
- **The invalid state comes from `aria-invalid`,** which `f.input` already writes, so the `ui-field` does not take the error as a prop.
- **The legend is a text `prop`,** because this version has no named slots.

### Creating a kit

```sh
boto plugin new boto-ui-acme --ui acme --prefix ui
```

The generator creates the kit inside the gem: its `ui.rb` (the marker `Boto::Web::UI` looks for), a `button` component with its template and CSS, the `hooks/` folder, `application.css`, and a test that renders the component with no app. The components load under `Boto::UI::Acme::Components`, so the kit's name stays out of every project's namespace.

```
boto-ui-acme/
├── lib/boto/ui/acme/ui.rb                       # Boto::Web::UI.define :acme, prefix: "ui"
└── lib/boto/ui/acme/src/
    ├── components/button.rb                     # Boto::UI::Acme::Components::Button
    ├── views/_components/button.html.erb        # the template of the component
    ├── views/_components/button.css             # the scoped style of the component
    └── assets/
        ├── application.css                      # global CSS of the kit
        └── hooks/                               # the kit's JavaScript modules
test/components/button_test.rb                   # Boto::Component.render, no app
```
{: data-file="boto-ui-acme/" }

- `--prefix` needs `--ui`, and `boto` is a reserved prefix. The gem's gemspec depends on `boto-rb-web`.

## Live updates

A view or a component subscribes to a channel with `subscribe`, and an operation publishes on it with `publish` (the `:pubsub` plugin must be in `config/plugins.rb`):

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

- **The event only signals:** the message does not go into the state. On arrival, the server runs the endpoint of the view again, with its signed params, and mounts the new return; only the states that changed go back to the browser. A component with `subscribe` does the same with its `source`.
- **`refresh`:** in a view, it is `reload`. In a component, it runs the `mount` again with the return of the `source`.
- **States that `mount` does not assign** (an open menu, the text the user is typing) stay as they are.
- **Without `:pubsub`:** the page never receives anything; `boto check` warns.

## Telemetry

With `plugin.use :telemetry` in `config/plugins.rb` (and the `boto-rb-telemetry` gem in the project's Gemfile), the management UI's monitor shows one row per page and one per action, refresh, block and mount, in the form `POST /_boto/web/<class>#<name>`, and the Services tab lists the pages with the `page` badge. The template does not turn the plugin on. See [Telemetry]({{ '/guide/telemetry/' | relative_url }}).

## Tests

Endpoints are tested by calling `call` directly, as the `boto g view` test does for the endpoint:

```ruby
value = Painel::Home::Index.new.call
```

A view is tested with `build`, which takes the value the endpoint returns and runs `mount`. `Boto::Component.render` returns the HTML of the template, as the page renders it, with no app or server. This is the test the `web` template generates:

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

The actions are plain methods and can be called directly on the built view:

```ruby
view = Painel::Views::Home::Index.build({ count: 0 })
view.bump(by: 2)
assert_includes Boto::Component.render(view), "Count: 2"
```

- **`call_endpoint` and `reload`** need an endpoint invoker. Pass `invoker:` to `build`: an object that answers `call(endpoint, **params)` with the serialized return, or raises a `Boto::Error`. The tests of the view itself (`test/boto/view_test.rb` in `boto-rb-web`) use a double of this kind.
- **Cookies and `browser` commands** need the request: in a test built with no request, `set_cookie` raises and the commands of `browser` are refused outside an action. Test them through the Rack stack, as below.
- **A component with a `source`** is built with `invoker:` too, and its `mount` gets the return of that invoker.
- **A page is tested through the Rack stack,** with the endpoint and the view together:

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

`boto g view` and `boto g component` generate their tests with a deliberate `flunk`: they fail until you write the assertion. `--skip-tests` does not generate the files.

## Generating views and components

```bash
boto g view painel orders/show            # the endpoint GET /orders/:id (if missing), its schema, the view and the tests
boto g view painel orders/index get /orders
boto g component painel cart --source orders/show   # src/components/cart.rb, its template and the test
```

The generators only work in `web` projects.

- `boto g view` writes the view in `views/` and its template beside it. If the project has no endpoint of that name, it writes the endpoint too, in `endpoints/`, with its schema, and the test of the endpoint, which calls `call` directly. If the endpoint exists, only the view is written.
- A view is a page: `boto g view` accepts only `get` routes. For another verb, write an endpoint with `boto g endpoint`, which is the same in a web project.
- `boto g component` writes the component in `components/`, with the `boto-cart` tag, and its template in `views/_components/`. `--source` names an endpoint of the project (`orders/show`), and the component mounts from it: the generator refuses an endpoint that does not exist.

## Migrating from `Boto::PageEndpoint`

The previous page class is gone. A page that used it becomes an endpoint and a view:

1. **Keep the route in the endpoint.** Rewrite the file in `endpoints/` as a `Boto::Endpoint`, with its `get`, its `param` and a `returns` schema, and move the data loading of `mount` into its `call`.
2. **Create the view in `views/`,** with the same path: `endpoints/orders/index.rb` mirrors `views/orders/index.rb`. Move the states, the `layout`, the `title` and the actions to it, and write `mount(value)` with the return of the endpoint. The template stays where it is, in `views/`.
3. **Replace the operations and repositories in the actions** with `call_endpoint`. Each write gets an endpoint with its verb and its schema, which carries the `:auth`, the `authorize` and the `rate_limit` of the project.
4. **Move the request reads to the endpoint:** the cookies that the page read through `request` become `cookie :name` and `get_cookie` in the endpoint; `principal` and the `authorize` are the endpoint's. The view keeps the cookies it writes in its actions (`set_cookie`).
5. **Keep the `subscribe`.** The view and the component keep the channel. The event runs the endpoint again, not the `mount` with the business code.
6. **Run `boto check`.** The `view_layer` check must pass, and each warning points to a file. Then run the tests: the endpoint is tested with `call`, and the view with `build`.

## Security

- **Endpoint first:** every change of data goes through an endpoint, with its `:auth`, `authorize` and `rate_limit`, including the ones that come from an action of a view. A view has no way to reach a repository or an operation.
- **Live updates without a leak:** the published event does not go into the view. The view runs its endpoint again, with the `:auth` and the `authorize`. Subscribing to another client's channel only reveals that something changed, never the data; a channel name with an id that the client cannot guess hides even that.
- **`source` of a component:** it runs with the principal of the request and the plugins of the endpoint, as `call_endpoint` does.
- **Signed snapshot:** each page and each action response carries a snapshot signed with HMAC-SHA256. It holds the class, the params, the `readonly` states and the path of the components. A tampered snapshot gets a `400` and nothing runs.
- **Validity:** the snapshot expires in 12 hours by default. Each response brings a new snapshot, so a page in use never expires. An expired snapshot gets a `400` with the reason `expired`: the runtime fetches the page again and repeats the action once. If it fails again, the error shows like any action's error. The period is configurable with `app.web snapshot_ttl:` (see [Configuration]({{ '/reference/configuration/' | relative_url }})).
- **Key:** the key comes from `BOTO_SECRET_KEY` (see [Environment variables]({{ '/reference/environment/' | relative_url }})). Outside `development`, the project does not start without it, and `boto deploy` refuses a web project without the key. In `development`, `boto run` generates one and writes it to the project's `.env.development.local`, which stays out of git, so restarting the server does not invalidate the open pages. Each use (snapshot, sessions) has its own subkey, derived with HKDF.
- **State is visible:** it goes to the browser, and so does a `store:`. A `:local`, `:session` or `:cookie` value is plain text in the browser. Never keep a secret in a `state`. `boto check` warns about states with names such as `password`, `token` and `secret`.
- **Cookies of a `store: :cookie` state** are readable by the browser's scripts (they are not `HttpOnly`). Use them only for presentation, such as the theme.
- **Session in a state:** what a page copies from `request.session` or from an `http_only` cookie into a `state` becomes visible in the browser. Keep it in `request.session`, which is encrypted. The cookie of `:sessions` is refused by `set_cookie` and `delete_cookie`.
- **Browser input:** states changed by the client, action arguments (`arg`), the `event` of an action and child props are coerced by their types, with a `422` when invalid. Nothing in them decides permission: the endpoint called by `call_endpoint` checks again. `readonly` changes only on the server, and only `action def` can be called.
- **Open redirect:** `browser.navigate` and `browser.replace` take only paths of the same site.
- **Plugins:** `:sessions` keeps the session in a signed and encrypted cookie, `:csrf` requires the token on each action, and `:secure_headers` sets the security headers. All three are in [Plugins]({{ '/reference/plugins/' | relative_url }}). `:csrf` covers the actions of the view, which go through the view's own stack.

## Warnings from `boto check`

`boto check` fails, with exit status `1`, on a view or a component that reaches an operation, a repository or a model (see [The rule is checked](#the-rule-is-checked)), and on a layout that asks `asset_path` for a name that `src/assets/` does not serve, with file and line. It also points out, without failing, these cases:

- a view whose endpoint has no route (the page is never reached);
- a view without a mirrored endpoint beside it in `endpoints/`;
- a template in `views/` that no page renders;
- a read that falls to the server, with file and line;
- a `client def` outside the subset;
- a Tailwind class built by interpolation;
- a state with the name of a secret;
- an attribute on a component's tag that is not one of its props, with file and line;
- a view or a component that uses `subscribe` in a project without `:pubsub`;
- a file at the top of `src/assets/` that is not served (see [Images and fonts](#images-and-fonts)).
