# frozen_string_literal: true

module Boto
  class Job
    # The retry and discard rules of a job. Immutable: each declaration returns a new policy.
    class ErrorPolicy
      DEFAULT_WAIT = 1
      # Caps the doubling wait, so a long retry chain never sleeps for days.
      MAX_WAIT = 3600
      RETRY = :retry
      DISCARD = :discard

      Rule = Data.define(:action, :targets, :attempts, :wait)
      Decision = Data.define(:action, :wait)

      FAIL = Decision.new(action: :fail, wait: 0)
      DISCARDED = Decision.new(action: :discard, wait: 0)

      def initialize(rules = [])
        @rules = rules.freeze
        freeze
      end

      def retry_on(*targets, attempts:, wait: DEFAULT_WAIT)
        validate_attempts!(attempts)
        validate_wait!(wait)
        with_rule(Rule.new(action: RETRY, targets: validate_targets(targets), attempts:, wait:))
      end

      def discard_on(*targets)
        with_rule(Rule.new(action: DISCARD, targets: validate_targets(targets), attempts: nil, wait: 0))
      end

      # The last declared rule that matches the error decides. `attempt` counts the failed try, from 1.
      def decide(error, attempt:)
        rule = @rules.reverse_each.find { |candidate| matches?(candidate, error) }
        return FAIL if rule.nil?
        return DISCARDED if rule.action == DISCARD
        return FAIL if attempt >= rule.attempts

        Decision.new(action: RETRY, wait: backoff(rule.wait, attempt))
      end

      private

      def with_rule(rule) = self.class.new([*@rules, rule])

      def matches?(rule, error) = rule.targets.any? { |target| target_matches?(target, error) }

      def target_matches?(target, error)
        return error.is_a?(target) unless target.is_a?(Symbol)

        error.is_a?(Failed) && error.code == target
      end

      def backoff(wait, attempt) = [wait * (2**(attempt - 1)), MAX_WAIT].min

      def validate_attempts!(attempts)
        return if attempts.is_a?(Integer) && attempts >= 1

        raise ArgumentError, "attempts must be an Integer >= 1"
      end

      def validate_wait!(wait)
        return if wait.is_a?(Numeric) && wait >= 0

        raise ArgumentError, "wait must be a number >= 0"
      end

      def validate_targets(targets)
        raise ArgumentError, "at least one exception class or failure code is required" if targets.empty?
        raise ArgumentError, "targets must be exception classes or Symbols" unless targets.all? { valid_target?(it) }

        targets.freeze
      end

      def valid_target?(target)
        target.is_a?(Symbol) || (target.is_a?(Class) && target <= Exception)
      end
    end
  end
end
