# frozen_string_literal: true

class Kitchen::Order < Boto::Model
  field :table_number, Integer
  field :code, String, max: 8
  field :status, String, max: 16
end
