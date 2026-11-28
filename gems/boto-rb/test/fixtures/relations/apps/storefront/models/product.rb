# frozen_string_literal: true

class Storefront::Product < Boto::Model
  field :name, String
  belongs_to :category
end
