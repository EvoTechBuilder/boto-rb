# frozen_string_literal: true

class Tasks::Board < Boto::Model
  field :name, String, max: 120
  # Nil until the first card change: a board created before the version column has no version.
  field :version, Integer, required: false
end
