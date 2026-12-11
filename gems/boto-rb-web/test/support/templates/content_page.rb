# frozen_string_literal: true

# Fixture: the endpoint of ContentPage.
class ContentPageApi < Boto::Endpoint
  get "/content"

  def call = {}
end

# Fixture: a view whose content, written in its own template, goes into a card.
class ContentPage < Boto::View
  self.endpoint = ContentPageApi

  state :note, String, default: "Pedido 42"

  action def close; end
end
