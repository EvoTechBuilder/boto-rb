---
title: Atualizações ao vivo
parent: Web
grand_parent: Gems
lang: pt-BR
permalink: /gems/web/live/
nav_order: 7
---

# Atualizações ao vivo

Uma view ou um componente assina um canal com `subscribe`, e uma operation publica nele com `publish` (o plugin `:pubsub` precisa estar em `config/plugins.rb`):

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

- **O evento só avisa:** a mensagem não entra no state. Ao chegar, o servidor roda de novo o endpoint da view, com os params assinados, e monta o retorno novo; só os states que mudaram voltam ao navegador. Um componente com `subscribe` faz o mesmo com o `source` dele.
- **`refresh`:** numa view, é o `reload`. Num componente, roda o `mount` de novo com o retorno do `source`.
- **States que o `mount` não atribui** (um menu aberto, o texto que o usuário está digitando) continuam como estão.
- **Sem `:pubsub`:** a página nunca recebe nada; `boto check` avisa.
