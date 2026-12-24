# frozen_string_literal: true

require "json"

module Boto
  module Jobs
    class Monitor
      # The params of a job as the panel shows them: sensitive names masked, long text and long lists cut. The mask is
      # the telemetry's filter (any object that answers filtered?(name)), so both agree on what is sensitive.
      class Params
        MASK = "[FILTERED]"
        TEXT_LIMIT = 200
        LIST_LIMIT = 20

        def initialize(mask)
          @mask = mask
        end

        # Takes the JSON text of a row. Text that is not a JSON object shows as no params.
        def call(text)
          value = JSON.parse(text.to_s)
          value.is_a?(Hash) ? hash_of(value) : {}
        rescue JSON::ParserError
          {}
        end

        private

        def hash_of(hash) = hash.to_h { |key, value| [key.to_s, value_of(key.to_s, value)] }

        def value_of(name, value)
          return MASK if @mask.filtered?(name)

          shape(name, value)
        end

        def shape(name, value)
          case value
          when Hash then hash_of(value)
          when Array then value.first(LIST_LIMIT).map { value_of(name, it) }
          when String then value[0, TEXT_LIMIT]
          else value
          end
        end
      end
    end
  end
end
