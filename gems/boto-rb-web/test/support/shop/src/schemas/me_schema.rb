# frozen_string_literal: true

module ShopProject
  # Fixture: the signed-in shopper, as the current-user component states it.
  class MeSchema < Boto::Schema
    field :name, String
  end
end
