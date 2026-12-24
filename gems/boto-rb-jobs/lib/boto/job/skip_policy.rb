# frozen_string_literal: true

module Boto
  class Job
    # The items a step may skip, up to `limit` of them. Immutable, so a step keeps the rule it was declared with.
    class SkipPolicy
      attr_reader :targets, :limit

      def initialize(targets, limit)
        @targets = ErrorTargets.validate(targets)
        @limit = validate_limit(limit)
        freeze
      end

      def skippable?(error) = ErrorTargets.match_any?(targets, error)

      private

      def validate_limit(limit)
        raise ArgumentError, "limit must be an Integer >= 1" unless limit.is_a?(Integer) && limit >= 1

        limit
      end
    end
  end
end
