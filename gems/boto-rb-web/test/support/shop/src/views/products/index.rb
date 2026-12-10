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

        # The redirect of the endpoint comes back as the value of call_endpoint: the action navigates to it.
        action def checkout
          receipt = call_endpoint(ShopProject::Checkout::Start)
          browser.navigate(receipt.location)
        end

        action def note(event) = self.clicked = event.target.id
      end
    end
  end
end
