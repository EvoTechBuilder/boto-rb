# frozen_string_literal: true

module Boto
  module Web
    # The validated app.web settings of one project; the core hands over the raw options.
    class Settings
      DEFAULT_SNAPSHOT_TTL = 12 * 60 * 60
      SNAPSHOT_TTL_MESSAGE = "web: snapshot_ttl must be a positive Integer (seconds)"
      # Reserved for the WebSocket transport (proposal 0050); HTTP with SSE is the only one today.
      TRANSPORTS = %i[http].freeze
      TRANSPORT_MESSAGE = "web: transport must be one of #{TRANSPORTS.map(&:inspect).join(", ")}".freeze

      attr_reader :snapshot_ttl, :transport

      def self.from(config) = new(**config.web)

      def initialize(snapshot_ttl: DEFAULT_SNAPSHOT_TTL, transport: TRANSPORTS.first)
        raise ArgumentError, SNAPSHOT_TTL_MESSAGE unless snapshot_ttl.is_a?(Integer) && snapshot_ttl.positive?
        raise ArgumentError, TRANSPORT_MESSAGE unless TRANSPORTS.include?(transport)

        @snapshot_ttl = snapshot_ttl
        @transport = transport
        freeze
      end
    end
  end
end
