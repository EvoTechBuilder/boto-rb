# frozen_string_literal: true

require "uri"

module Boto
  class Configuration
    # The WebSocket settings of a project (app.sockets): the origins allowed to open a socket, the largest message
    # and the messages per second each client may send. A call changes only the options it names; the others keep
    # their current values.
    class Sockets
      Settings = Data.define(:origins, :max_message_size, :messages_per_second)

      DEFAULT_MAX_MESSAGE_SIZE = 64 * 1024
      DEFAULT_MESSAGES_PER_SECOND = 50
      DEFAULTS = Settings.new(origins: [].freeze, max_message_size: DEFAULT_MAX_MESSAGE_SIZE,
                              messages_per_second: DEFAULT_MESSAGES_PER_SECOND)

      ORIGIN_SCHEMES = %w[http https].freeze
      INTEGER_KEYS = %i[max_message_size messages_per_second].freeze
      INTEGER_MESSAGE = "sockets: %<key>s must be a positive Integer"
      ORIGINS_MESSAGE = "sockets: origins must be an Array of Strings"
      WILDCARD_MESSAGE = "sockets: origins does not accept \"*\": list each origin"
      INVALID_ORIGIN_MESSAGE = "sockets: invalid origin %<origin>s (expected scheme://host[:port])"

      attr_reader :settings

      def initialize
        @settings = DEFAULTS
      end

      # Keyword defaults are the current values, so omitted options are kept. A refused call changes nothing.
      def declare(origins: @settings.origins, max_message_size: @settings.max_message_size,
                  messages_per_second: @settings.messages_per_second)
        candidate = Settings.new(origins: normalize_origins(origins), max_message_size:, messages_per_second:)
        validate_integers!(candidate)
        @settings = candidate
      end

      private

      def normalize_origins(origins)
        raise ArgumentError, ORIGINS_MESSAGE unless origins.is_a?(Array) && origins.all?(String)

        origins.map { |origin| normalize_origin(origin) }.uniq.each(&:freeze).freeze
      end

      # Keeps only scheme://host[:port], lowercased and without the default port of the scheme.
      def normalize_origin(origin)
        raise ArgumentError, WILDCARD_MESSAGE if origin.include?("*")

        uri = parse_origin(origin)
        raise ArgumentError, format(INVALID_ORIGIN_MESSAGE, origin: origin.inspect) unless origin_uri?(uri)

        "#{uri.scheme}://#{uri.host}#{port_suffix(uri)}"
      end

      def parse_origin(origin)
        URI.parse(origin.downcase)
      rescue URI::InvalidURIError
        nil
      end

      def origin_uri?(uri)
        !uri.nil? && ORIGIN_SCHEMES.include?(uri.scheme) && !uri.host.to_s.empty? &&
          uri.path.empty? && uri.query.nil? && uri.fragment.nil? && uri.userinfo.nil?
      end

      def port_suffix(uri)
        uri.port == uri.default_port ? "" : ":#{uri.port}"
      end

      def validate_integers!(candidate)
        INTEGER_KEYS.each do |key|
          value = candidate.public_send(key)
          raise ArgumentError, format(INTEGER_MESSAGE, key:) unless value.is_a?(Integer) && value.positive?
        end
      end
    end
  end
end
