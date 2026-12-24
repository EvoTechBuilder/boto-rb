# frozen_string_literal: true

module Boto
  class Job
    # The targets of a retry, discard or skip rule: exception classes, or Symbols matching a Failed code.
    module ErrorTargets
      EMPTY_MESSAGE = "at least one exception class or failure code is required"
      INVALID_MESSAGE = "targets must be exception classes or Symbols"

      # Returns the targets frozen, so a rule keeps the list it was declared with.
      def self.validate(targets)
        raise ArgumentError, EMPTY_MESSAGE if targets.empty?
        raise ArgumentError, INVALID_MESSAGE unless targets.all? { valid?(it) }

        targets.freeze
      end

      def self.match_any?(targets, error) = targets.any? { match?(it, error) }

      def self.match?(target, error)
        return error.is_a?(target) unless target.is_a?(Symbol)

        error.is_a?(Failed) && error.code == target
      end

      def self.valid?(target)
        target.is_a?(Symbol) || (target.is_a?(Class) && target <= Exception)
      end

      private_class_method :valid?
    end
  end
end
