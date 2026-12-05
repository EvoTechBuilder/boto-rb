# frozen_string_literal: true

# A page with a fixed list of products: each row renders a stock badge with its own count.
class Backoffice::Views::Products::Index < Boto::View
  get "/products"

  computed def products = [{ name: "Caneca", stock: 4 }, { name: "Camiseta", stock: 0 }]
end
