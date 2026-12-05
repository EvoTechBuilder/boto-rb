# frozen_string_literal: true

require "json"

module Boto
  module Web
    # The JSON answer of a transport, as the Rack response the App passes through.
    module Transports
      JSON_TYPE = "application/json"

      module_function

      def json(status, body)
        App::RackResponse.new(status: status, headers: { "content-type" => JSON_TYPE }, body: [JSON.generate(body)])
      end
    end
  end
end
