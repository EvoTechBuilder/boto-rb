# frozen_string_literal: true

module Boto
  module PubSub
    # One message on a channel. `data` is the JSON already decoded; `id` is the optional SSE event id.
    Message = Data.define(:channel, :event, :data, :id)
  end
end
