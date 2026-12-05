# frozen_string_literal: true

module Boto
  module Web
    # The validated app.web settings of one project; the core hands over the raw options.
    class Settings
      DEFAULT_SNAPSHOT_TTL = 12 * 60 * 60
      SNAPSHOT_TTL_MESSAGE = "web: snapshot_ttl must be a positive Integer (seconds)"

      attr_reader :snapshot_ttl

      def self.from(config) = new(**config.web)

      def initialize(snapshot_ttl: DEFAULT_SNAPSHOT_TTL)
        raise ArgumentError, SNAPSHOT_TTL_MESSAGE unless snapshot_ttl.is_a?(Integer) && snapshot_ttl.positive?

        @snapshot_ttl = snapshot_ttl
        freeze
      end
    end
  end
end
