# frozen_string_literal: true

module Boto
  class Endpoint
    module Dsl
      # The rate_limit declaration of an endpoint: one rule, checked by the :rate_limit store of the project.
      module RateLimit
        # key: a param or body field name (read per request), or a callable that receives the args.
        def rate_limit(limit:, period:, key:)
          raise ArgumentError, RATE_LIMIT_DUPLICATE_MESSAGE if @rate_limit_rule
          raise ArgumentError, RATE_LIMIT_KEY_MESSAGE unless key.is_a?(Symbol) || key.respond_to?(:call)

          @rate_limit_rule = RateLimitRule.new(limit:, period:, key:)
        end

        attr_reader :rate_limit_rule

        private

        # Same reason as Security#ensure_known_authorization_keys!: a typo would answer 500 on every request.
        def compile_rate_limit_key
          key = @rate_limit_rule&.key
          return unless key.is_a?(Symbol) && !rate_limit_key_known?(key)

          raise ArgumentError, format(RATE_LIMIT_UNKNOWN_MESSAGE, key: key)
        end

        def rate_limit_key_known?(key)
          params.names.include?(key) || body_schema&.fields&.any? { |field| field.name == key }
        end
      end
    end
  end
end
