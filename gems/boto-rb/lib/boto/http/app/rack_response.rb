# frozen_string_literal: true

module Boto
  class App
    # A response an endpoint builds itself (an HTML page, an action's JSON with its own status). The ResponseBuilder
    # passes it through instead of serializing the return value.
    RackResponse = Data.define(:status, :headers, :body) do
      def to_a = [status, headers, body]
    end
  end
end
