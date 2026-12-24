# frozen_string_literal: true

class Tickets::TypingSchema < Boto::Schema
  field :user_id, Integer
  field :active, Boto::Boolean
end
