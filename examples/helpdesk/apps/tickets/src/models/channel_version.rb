# frozen_string_literal: true

class Tickets::ChannelVersion < Boto::Model
  field :name, String, max: 100
  field :version, Integer, min: 0
end
