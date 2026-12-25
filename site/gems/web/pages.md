---
title: Pages and views
parent: Web
grand_parent: Gems
lang: en
permalink: /gems/web/pages/
nav_order: 2
---

# Pages and views

A page is an endpoint, which gives the data, plus a view, which shows it and answers what the user does.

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

## Actions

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
- **`browser`:** the commands of the action run in the browser, after the states of the response (see [Browser objects](#browser-objects)).

## Browser objects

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

## Navigation

An `<a href>` to a view of the same project changes the page without reloading: the runtime fetches the HTML, swaps the `<body>` and updates the history. To force the usual navigation, use `data-reload` on the link. Links with `download` also take the normal path.
