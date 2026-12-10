# frozen_string_literal: true

class Tickets::MessageRepository < Boto::Repository
  entity Tickets::Message
  table :messages
end
