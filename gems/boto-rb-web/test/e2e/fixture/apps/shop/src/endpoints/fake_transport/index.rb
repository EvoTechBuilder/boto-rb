# frozen_string_literal: true

module Shop
  module FakeTransport
    # The page runs on a MemoryTransport whose handler is in the browser (see the :fake layout): no request leaves it.
    class Index < Boto::Endpoint
      get "/fake-transport"
      returns EmptySchema

      def call = {}
    end
  end
end
