# frozen_string_literal: true

module Boto
  module Orm
    class Transaction
      # The options of one transaction, checked before any SQL is sent.
      class Options < Data.define(:isolation, :savepoint, :rollback)
        KEYS = %i[isolation savepoint rollback].freeze
        ROLLBACK_ALWAYS = :always

        def self.parse(given)
          check_keys(given)
          check_rollback(given[:rollback])
          new(isolation: given[:isolation], savepoint: given.fetch(:savepoint, false), rollback: given[:rollback])
        end

        def self.check_keys(given)
          unknown = given.keys - KEYS
          return if unknown.empty?

          raise ArgumentError,
                "unknown transaction option #{unknown.map(&:inspect).join(', ')}, accepted: #{KEYS.join(', ')}"
        end

        def self.check_rollback(value)
          return if value.nil? || value == ROLLBACK_ALWAYS

          raise ArgumentError, "rollback: accepts only :always, got #{value.inspect}"
        end
      end
    end
  end
end
