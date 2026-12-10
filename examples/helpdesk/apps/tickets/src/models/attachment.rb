# frozen_string_literal: true

class Tickets::Attachment < Boto::Model
  field :ticket_id, Integer
  field :author_id, Integer
  field :filename, String, max: 255
  field :content_type, String, max: 100
  field :size, Integer, min: 0
end
