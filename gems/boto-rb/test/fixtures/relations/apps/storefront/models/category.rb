# frozen_string_literal: true

class Storefront::Category < Boto::Model
  field :name, String
  has_many :products
end
