# frozen_string_literal: true

class Tickets::Message < Boto::Model
  field :ticket_id, Integer
  field :author_id, Integer
  field :text, String, min: 1, max: 4000
end
