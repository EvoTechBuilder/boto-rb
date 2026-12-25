---
title: Live updates
parent: Web
grand_parent: Gems
lang: en
permalink: /gems/web/live/
nav_order: 7
---

# Live updates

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
