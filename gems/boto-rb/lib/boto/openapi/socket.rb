# frozen_string_literal: true

module Boto
  module OpenAPI
    # The documentation of an endpoint that upgrades to a WebSocket: its 101 switch, the events each side
    # exchanges and the error statuses every socket can answer.
    module Socket
      DESCRIPTION = "WebSocket"
      EXTENSION = "x-boto-socket"
      STATUS = 101
      ERROR_CODES = [FORBIDDEN, UPGRADE_REQUIRED, TOO_MANY_REQUESTS, SERVICE_UNAVAILABLE].freeze

      def self.response = { "description" => DESCRIPTION }

      def self.extension(contract)
        { "receives" => EventStream.refs(contract.receives), "sends" => EventStream.refs(contract.sends) }
      end

      def self.schemas(contract) = contract.receives.values + contract.sends.values
    end
  end
end
