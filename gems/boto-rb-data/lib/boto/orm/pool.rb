# frozen_string_literal: true

module Boto
  module Orm
    # Lends connections to the fibers that query. A fiber keeps one only while it runs a transaction.
    class Pool
      EMPTY_BINDS = Adapters::EMPTY_BINDS

      # Called by Boto::Orm.connect, the only place a Pool is built.
      def self.check_options!(size, checkout_timeout, prepared_statements)
        raise ArgumentError, "size must be an Integer >= 1, got #{size.inspect}" unless size.is_a?(Integer) && size >= 1
        unless checkout_timeout.is_a?(Numeric) && checkout_timeout.positive?
          raise ArgumentError, "checkout_timeout must be a Numeric > 0, got #{checkout_timeout.inspect}"
        end
        return if [true, false].include?(prepared_statements)

        raise ArgumentError, "prepared_statements must be true or false, got #{prepared_statements.inspect}"
      end

      attr_reader :error_output, :schema, :ddl

      def initialize(target, size:, checkout_timeout:, time_zone: nil, prepared_statements: true, error_output: $stderr)
        @target = target
        @error_output = error_output
        @connections = Connections.new(target, size: size, checkout_timeout: checkout_timeout, time_zone: time_zone,
                                               prepared_statements: prepared_statements)
        @instrumentation = Instrumentation.new
        # Thread#[] is fiber-local and a child fiber starts empty; Fiber[] would hand the connection to it.
        @owner_key = :"boto_orm_owner_#{object_id}"
        @executor = Query::Executor.new(self)
        @schema = Schema.for(self)
        @ddl = Ddl.new(self)
      end

      def dialect
        @target.dialect
      end

      def query(table)
        Query.new(table: table, dialect: dialect, executor: @executor)
      end

      def select(sql, binds = EMPTY_BINDS, decoders: nil, &)
        with_connection do |adapter|
          @instrumentation.measure(sql) do
            adapter.select(sql, binds, decoders: decoders, &)
          end
        end
      end

      def select_column(sql, binds = EMPTY_BINDS, decoder: nil)
        with_connection do |adapter|
          @instrumentation.measure(sql) { adapter.select_column(sql, binds, decoder: decoder) }
        end
      end

      def select_with_columns(sql, binds = EMPTY_BINDS)
        with_connection { |adapter| @instrumentation.measure(sql) { adapter.select_with_columns(sql, binds) } }
      end

      def execute(sql, binds = EMPTY_BINDS)
        with_connection { |adapter| @instrumentation.measure(sql) { adapter.execute(sql, binds) } }
      end

      def insert(sql, binds = EMPTY_BINDS)
        with_connection { |adapter| @instrumentation.measure(sql) { adapter.insert(sql, binds) } }
      end

      # A transaction opened inside the block takes a second connection: with size: 1 it waits for PoolTimeout.
      def with_connection
        hold = current_hold
        return yield(hold.adapter) if hold

        adapter = @connections.checkout
        begin
          yield adapter
        ensure
          @connections.checkin(adapter)
        end
      end

      def transaction(**options, &)
        Transaction.run(self, options, &)
      end

      # Run after the outermost transaction commits, in registration order; at once outside a transaction.
      def after_commit(&) = Transaction.after_commit(self, &)

      # Run after the outermost transaction rolls back; ignored outside a transaction.
      def after_rollback(&) = Transaction.after_rollback(self, &)

      # Keeps one connection for the fiber until the block ends; the transaction uses it through with_connection.
      def hold_connection
        adapter = @connections.checkout
        begin
          hold = Hold.new(adapter, 0)
          Thread.current[@owner_key] = hold
          yield hold
        ensure
          Thread.current[@owner_key] = nil
          @connections.checkin(adapter)
        end
      end

      def current_hold
        Thread.current[@owner_key]
      end

      def stats
        @connections.stats
      end

      def disconnect
        @connections.close
      end

      def instrument(&block)
        @instrumentation.subscribe(block)
      end

      def unsubscribe(handle)
        @instrumentation.unsubscribe(handle)
      end

      def inspect
        "#<#{self.class.name} #{Url.masked(@target.url)}>"
      end
    end
  end
end
