# frozen_string_literal: true

class Tickets::MessageInputSchema < Boto::Schema
  field :text, String, min: 1, max: 4000
end
