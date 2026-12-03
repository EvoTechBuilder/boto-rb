# frozen_string_literal: true

class Sales::ProductRepository < Boto::Repository
  entity Catalog::Product
  table :products
end
