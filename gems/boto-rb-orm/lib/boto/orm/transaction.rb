# frozen_string_literal: true

module Boto
  module Orm
    # One transaction on the connection a fiber holds. The outermost one takes the connection; inner ones join it.
    class Transaction
      BEGIN_SQL = "BEGIN"
      COMMIT_SQL = "COMMIT"
      ROLLBACK_SQL = "ROLLBACK"
      SAVEPOINT_PREFIX = "boto_orm_sp_"

      def self.run(pool, options, &block)
        settings = Options.parse(options)
        hold = pool.current_hold
        return new(pool, hold, settings).nested(&block) if hold

        pool.hold_connection { |fresh| new(pool, fresh, settings).outer(&block) }
      end

      def initialize(pool, hold, options)
        @pool = pool
        @hold = hold
        @options = options
      end

      def outer(&block)
        isolation = isolation_sql
        @pool.execute(BEGIN_SQL)
        scope(isolation, COMMIT_SQL, ROLLBACK_SQL, &block)
      end

      def nested(&block)
        raise ArgumentError, "isolation: applies only to the outermost transaction" if @options.isolation
        return yield unless @options.savepoint

        name = "#{SAVEPOINT_PREFIX}#{@hold.depth}"
        dialect = @pool.dialect
        @pool.execute(dialect.savepoint_sql(name))
        scope(nil, dialect.release_savepoint_sql(name), dialect.rollback_to_savepoint_sql(name), &block)
      end

      private

      def isolation_sql
        level = @options.isolation
        level && @pool.dialect.isolation_sql(level)
      end

      # Any exit from the block rolls back, Fiber stops included; the statement that opens the scope runs inside it.
      def scope(opening, exit_sql, abort_sql)
        @hold.depth += 1
        @pool.execute(opening) if opening
        result = yield
      rescue Exception
        leave(abort_sql)
        raise
      else
        leave(@options.rollback ? abort_sql : exit_sql)
        result
      end

      def leave(sql)
        @hold.depth -= 1
        @pool.execute(sql)
      end
    end
  end
end
