# frozen_string_literal: true

module ShopProject
  # Fixture: a page whose stock badge reads product 9, which authorize denies: the whole page answers the error.
  class Vault < Boto::Endpoint
    get "/vault"
    returns ProductSchema

    def call = { id: 1, name: "Cofre" }
  end
end
