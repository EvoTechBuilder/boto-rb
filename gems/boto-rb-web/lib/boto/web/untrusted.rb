# frozen_string_literal: true

require "rack"

module Boto
  module Web
    # Reads what the browser sends (an envelope, an event) as untrusted input: a value of the wrong type, or too big,
    # becomes nil, so a bad client never raises here.
    module Untrusted
      MAX_TEXT = 1024
      MAX_VALUE = 65_536
      MAX_KEYS = 32
      MAX_KEY = 64
      MAX_LOCATION = 2048
      DATA_KEY = /\A[a-zA-Z0-9]+\z/

      module_function

      def text(value, max: MAX_TEXT) = value.is_a?(String) && value.bytesize <= max ? value : nil

      def flag(value) = [true, false].include?(value) ? value : nil

      # A coordinate can come as a Float (a zoomed page): rounded, and a non-finite one is nil.
      def number(value) = value.is_a?(Numeric) && value.finite? ? value.round : nil

      # The data-* attributes of an element, from the browser's dataset keys (camelCase, as itemId): the first MAX_KEYS
      # pairs whose key is letters and digits up to MAX_KEY and whose value is text. The keys become Symbols in
      # snake_case (item_id). Frozen.
      def data(value)
        return {}.freeze unless value.is_a?(Hash)

        value.first(MAX_KEYS).each_with_object({}) do |(key, item), pairs|
          pairs[data_key(key)] = item if data_key?(key) && text(item)
        end.freeze
      end

      def data_key?(key) = key.is_a?(String) && key.bytesize <= MAX_KEY && DATA_KEY.match?(key)

      def data_key(key) = key.is_a?(String) ? key.gsub(/[A-Z]/) { "_#{_1.downcase}" }.to_sym : nil

      # A query string as Rack parses it; a malformed one (a bad %-escape) is no query at all.
      def query(raw)
        Rack::Utils.parse_query(raw.to_s)
      rescue ArgumentError
        {}
      end
    end
  end
end
