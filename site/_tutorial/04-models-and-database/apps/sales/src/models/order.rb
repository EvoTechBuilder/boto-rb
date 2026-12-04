# frozen_string_literal: true

class Sales::Order < Boto::Model
  belongs_to :product, model: "Catalog::Product"
  field :quantity, Integer
end
