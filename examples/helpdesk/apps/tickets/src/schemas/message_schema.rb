# frozen_string_literal: true

class Tickets::MessageSchema < Boto::Schema
  field :id, Integer
  field :ticket_id, Integer
  field :author_id, Integer
  field :text, String
end
