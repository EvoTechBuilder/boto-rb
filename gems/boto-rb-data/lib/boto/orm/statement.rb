# frozen_string_literal: true

module Boto
  module Orm
    # SQL built once (at boot) and run many times: the pool does the work, the statement only checks the binds.
    class Statement
      KINDS = %i[select execute insert].freeze

      attr_reader :sql, :arity, :kind, :decoders

      def initialize(sql:, arity:, kind:, decoders: nil)
        raise ArgumentError, "kind must be one of #{KINDS.join(', ')}, got #{kind.inspect}" unless KINDS.include?(kind)
        raise ArgumentError, "decoders only apply to select statements" if decoders && kind != :select

        @sql = -sql
        @arity = arity
        @kind = kind
        @decoders = decoders&.then { _1.frozen? ? _1 : _1.dup.freeze }
        freeze
      end

      def call(pool, binds)
        check_binds!(binds)
        case kind
        when :select then pool.select(sql, binds, decoders: decoders)
        when :execute then pool.execute(sql, binds)
        when :insert then pool.insert(sql, binds)
        end
      end

      # Yields each row of a select as it arrives, without the Array of rows.
      def each(pool, binds, &block)
        check_binds!(binds)
        raise ArgumentError, "each only runs a select, this statement is #{kind}" unless kind == :select

        pool.select(sql, binds, decoders: decoders, &block)
      end

      private

      def check_binds!(binds)
        return if binds.size == arity

        raise ArgumentError, "statement takes #{arity} binds, got #{binds.size}"
      end
    end
  end
end
