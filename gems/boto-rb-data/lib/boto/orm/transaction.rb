# frozen_string_literal: true

module Boto
  module Orm
    # One transaction on the connection a fiber holds. The outermost one takes the connection; inner ones join it.
    class Transaction
      COMMIT_SQL = "COMMIT"
      ROLLBACK_SQL = "ROLLBACK"
      SAVEPOINT_PREFIX = "boto_orm_sp_"

      # Outside any transaction the block runs at once; directly inside test_transaction it runs at once too.
      def self.after_commit(pool, &block)
        hold = pool.current_hold
        return yield if hold.nil? || test_level?(hold)

        (hold.hooks ||= Hooks.new).add_commit(block)
      end

      def self.after_rollback(pool, &block)
        hold = pool.current_hold
        return if hold.nil? || test_level?(hold)

        (hold.hooks ||= Hooks.new).add_rollback(block)
      end

      def self.test_level?(hold)
        hold.test_depth == hold.depth
      end

      def self.run(pool, options, &)
        settings = Options.parse(options)
        hold = pool.current_hold
        return new(pool, hold, settings).nested(&) if hold

        new(pool, nil, settings).outermost(&)
      end

      def initialize(pool, hold, options)
        @pool = pool
        @hold = hold
        @options = options
      end

      # The hooks wait for the connection to go back to the pool: after_commit blocks must not hold it.
      def outermost(&)
        @outermost = true
        @pool.hold_connection do |fresh|
          @hold = fresh
          outer(&)
        end
      ensure
        run_deferred
      end

      def outer(&)
        isolation = isolation_sql
        # rollback: :always is test_transaction's level; the application's transactions inside it are its boundaries.
        @hold.test_depth = @hold.depth + 1 if @options.rollback
        @pool.execute(@pool.dialect.begin_sql)
        scope(isolation, COMMIT_SQL, ROLLBACK_SQL, :commit, &)
      end

      def nested(&)
        raise ArgumentError, "isolation: applies only to the outermost transaction" if @options.isolation
        return yield unless @options.savepoint || boundary?
        return scope(nil, nil, nil, :commit, &) unless @options.savepoint

        savepoint(boundary? ? :commit : :release, &)
      end

      private

      def boundary?
        self.class.test_level?(@hold)
      end

      def savepoint(success, &)
        name = "#{SAVEPOINT_PREFIX}#{@hold.depth}"
        dialect = @pool.dialect
        @pool.execute(dialect.savepoint_sql(name))
        scope(nil, dialect.release_savepoint_sql(name), dialect.rollback_to_savepoint_sql(name), success, &)
      end

      def isolation_sql
        level = @options.isolation
        level && @pool.dialect.isolation_sql(level)
      end

      # Any exit from the block rolls back, Fiber stops included; the statement that opens the scope runs inside it.
      # Each level sets its hooks aside on entry, so the ones it registers are its own.
      def scope(opening, exit_sql, abort_sql, success)
        parent = enter
        @pool.execute(opening) if opening
        result = yield
      rescue Exception
        leave(abort_sql, parent, :rollback)
        raise
      else
        leave(@options.rollback ? abort_sql : exit_sql, parent, @options.rollback ? :rollback : success)
        result
      end

      def enter
        parent = @hold.hooks
        @hold.hooks = nil
        @hold.depth += 1
        parent
      end

      def leave(sql, parent, outcome)
        frame = @hold.hooks
        @hold.hooks = parent
        @hold.depth -= 1
        @pool.execute(sql) if sql
        settle(frame, parent, outcome) if frame
      end

      def settle(frame, parent, outcome)
        if outcome == :release
          @hold.hooks = parent ? parent.absorb(frame) : frame
        elsif @outermost
          @deferred = [frame, outcome]
        else
          run(frame, outcome)
        end
      end

      def run_deferred
        return unless @deferred

        frame, outcome = @deferred
        run(frame, outcome)
      end

      def run(frame, outcome)
        outcome == :commit ? frame.run_commits : frame.run_rollbacks
      end
    end
  end
end
