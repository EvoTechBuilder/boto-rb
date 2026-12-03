# frozen_string_literal: true

require "bigdecimal"
require "date"
require "json"

module Boto
  # Pub/sub behind the server-sent events: the wire format of each message and the errors of the store.
  module PubSub
    PUBLIC_DETAIL = "pub/sub unavailable"
    MAX_ID_BYTES = 256
    FORBIDDEN_ID = /[\r\n\0]/

    # Keeps the detail for the log; the HTTP response only ever carries PUBLIC_DETAIL.
    module Unavailability
      def initialize(log_detail = nil)
        super(PUBLIC_DETAIL)
        @log_detail = log_detail
      end

      def message = @log_detail ? "#{PUBLIC_DETAIL}: #{@log_detail}" : PUBLIC_DETAIL
    end

    class NotConfigured < Boto::Error::ServiceUnavailable
      include Unavailability
    end

    class Unavailable < Boto::Error::ServiceUnavailable
      include Unavailability
    end

    # Raised by a transaction that cannot publish; declared here, raised by the transaction code.
    class TransactionError < StandardError; end

    # Serializes one message as the JSON the subscribers decode. Raises ArgumentError for anything JSON cannot hold.
    def self.encode(event, data, id)
      raise ArgumentError, "invalid id: #{id.inspect}" unless valid_id?(id)

      body = { "event" => event.to_s, "data" => plain(data) }
      body["id"] = id unless id.nil?
      JSON.generate(body, strict: true)
    rescue JSON::GeneratorError => error
      raise ArgumentError, error.message
    end

    # Models become their Hash of attributes, at any depth. Time, Date and BigDecimal are written as the schemas write
    # them, so the subscriber's schema coerces them back; anything else JSON cannot hold is left for strict to reject.
    def self.plain(data)
      case data
      when Boto::Model then plain(data.to_h)
      when Hash then data.to_h { |key, value| [key, plain(value)] }
      when Array then data.map { |value| plain(value) }
      when Time then Types::Scalar::TIME_DUMPER.call(data)
      when Date then Types::Scalar::DATE_DUMPER.call(data)
      when BigDecimal then data.finite? ? Types::Scalar::DECIMAL_DUMPER.call(data) : data
      else data
      end
    end
    private_class_method :plain

    def self.decode(channel, payload)
      body = JSON.parse(payload)
      Message.new(channel: channel, event: body["event"].to_sym, data: body["data"], id: body["id"])
    end

    # An SSE id is written as one line, so it cannot carry line breaks or NUL.
    def self.valid_id?(id)
      case id
      when nil, Integer then true
      when String then id.bytesize <= MAX_ID_BYTES && !FORBIDDEN_ID.match?(id)
      else false
      end
    end
  end
end
