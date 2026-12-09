# frozen_string_literal: true

# The page's data: the view of the same name mounts it. The browser sends the click, the server changes the count.
class Storefront::Home::Index < Boto::Endpoint
  get "/"
  returns Storefront::CounterSchema

  def call = { count: 0 }
end
