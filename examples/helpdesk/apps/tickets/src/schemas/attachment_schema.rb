# frozen_string_literal: true

class Tickets::AttachmentSchema < Boto::Schema
  field :id, Integer
  field :ticket_id, Integer
  field :author_id, Integer
  field :filename, String
  field :content_type, String
  field :size, Integer
end
