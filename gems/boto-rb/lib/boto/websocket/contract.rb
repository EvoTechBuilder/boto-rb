# frozen_string_literal: true

module Boto
  module WebSocket
    # The events of an endpoint socket: each direction maps the event name to its Boto::Schema class.
    Contract = Data.define(:receives, :sends)
  end
end
