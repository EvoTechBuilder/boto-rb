# frozen_string_literal: true

module Boto
  class Configuration
    # The SSE settings of a project (app.streams): the heartbeat and duration of each stream and the limits the
    # Stream::Registry applies. A call changes only the options it names; the others keep their current values.
    class Streams
      Settings = Data.define(:heartbeat, :max_duration, :max_connections, :max_per_client, :queue_size)

      DEFAULT_HEARTBEAT = 15
      DEFAULT_MAX_DURATION = 3600
      DEFAULT_MAX_CONNECTIONS = 1_000
      DEFAULT_MAX_PER_CLIENT = 20
      DEFAULT_QUEUE_SIZE = 100
      DEFAULTS = Settings.new(heartbeat: DEFAULT_HEARTBEAT, max_duration: DEFAULT_MAX_DURATION,
                              max_connections: DEFAULT_MAX_CONNECTIONS, max_per_client: DEFAULT_MAX_PER_CLIENT,
                              queue_size: DEFAULT_QUEUE_SIZE)

      NUMBER_KEYS = %i[heartbeat max_duration].freeze
      INTEGER_KEYS = %i[max_connections max_per_client queue_size].freeze
      NUMBER_MESSAGE = "streams: %<key>s must be a positive number"
      INTEGER_MESSAGE = "streams: %<key>s must be a positive Integer"
      CLIENT_LIMIT_MESSAGE = "streams: max_per_client (%<per_client>d) cannot be above max_connections (%<connections>d)"

      attr_reader :settings

      def initialize
        @settings = DEFAULTS
      end

      # Keyword defaults are the current values, so omitted options are kept. A refused call changes nothing.
      def declare(heartbeat: @settings.heartbeat, max_duration: @settings.max_duration,
                  max_connections: @settings.max_connections, max_per_client: @settings.max_per_client,
                  queue_size: @settings.queue_size)
        candidate = Settings.new(heartbeat:, max_duration:, max_connections:, max_per_client:, queue_size:)
        validate!(candidate)
        @settings = candidate
      end

      private

      def validate!(candidate)
        values = candidate.to_h
        NUMBER_KEYS.each do |key|
          raise ArgumentError, format(NUMBER_MESSAGE, key:) unless positive_number?(values[key])
        end
        INTEGER_KEYS.each do |key|
          raise ArgumentError, format(INTEGER_MESSAGE, key:) unless positive_integer?(values[key])
        end
        return if candidate.max_per_client <= candidate.max_connections

        raise ArgumentError, format(CLIENT_LIMIT_MESSAGE, per_client: candidate.max_per_client,
                                                          connections: candidate.max_connections)
      end

      def positive_number?(value) = (value.is_a?(Integer) || value.is_a?(Float)) && value.positive?

      def positive_integer?(value) = value.is_a?(Integer) && value.positive?
    end
  end
end
