# frozen_string_literal: true

require "uri"

module Boto
  module Telemetry
    # Masks the values of query parameters whose names look sensitive.
    class Filter
      FILTERED = "[FILTERED]"
      DEFAULT_TERMS = %w[password passwd secret token authorization api_key apikey cookie session
                         x-amz-signature x-amz-credential].freeze
      # Whole names only: "code" inside the defaults would also mask zipcode and encode.
      EXACT_TERMS = %w[code state].freeze
      PARAM_SEPARATOR = "&"
      VALUE_SEPARATOR = "="

      def initialize(extra: [])
        @pattern = Regexp.union((DEFAULT_TERMS + extra).map { |term| normalize(term) })
      end

      def filtered?(name)
        normalized = normalize(decode(name))
        EXACT_TERMS.include?(normalized) || @pattern.match?(normalized)
      end

      def query(string)
        return string if string.nil? || string.empty?

        string.split(PARAM_SEPARATOR, -1).map { |pair| mask_pair(pair) }.join(PARAM_SEPARATOR)
      end

      private

      def mask_pair(pair)
        name, separator, _value = pair.partition(VALUE_SEPARATOR)
        return pair if separator.empty? || !filtered?(name)

        "#{name}#{VALUE_SEPARATOR}#{FILTERED}"
      end

      # Decoded only to match names like "%74oken"; the output keeps the raw name.
      def decode(name)
        URI.decode_www_form_component(name)
      rescue ArgumentError
        name
      end

      def normalize(name)
        name.downcase.tr("-", "_")
      end
    end
  end
end
