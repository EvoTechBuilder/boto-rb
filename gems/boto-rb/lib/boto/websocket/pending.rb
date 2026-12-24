# frozen_string_literal: true

module Boto
  module WebSocket
    # What a socket endpoint returns from `connect`. A subclass of Stream::Pending on purpose: EndpointRunner adopts
    # the subscriptions with is_a?(Stream::Pending), while the App tells a socket apart from an SSE stream by class.
    class Pending < Boto::Stream::Pending; end
  end
end
