# frozen_string_literal: true

module Shop
  module ServerBlock
    # The shipping line calls a constant, so its block is rendered on the server when count changes.
    class Index < Boto::Endpoint
      get "/server-block"
      returns EmptySchema

      def call = {}
    end
  end
end
