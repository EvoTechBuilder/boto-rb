# frozen_string_literal: true

require "sqlite3"

module Boto
  module Orm
    module Adapters
      # One SQLite connection. Rows come out as Arrays in column order; the pool (task 7) decides how many exist.
      class Sqlite
        MEMORY_PATHS = ["", ":memory:"].freeze
        # The library loaded at run time, which runs the SQL (SQLITE_VERSION is the one the gem was built against):
        # the joins check it without a round trip to the database.
        VERSION = SQLite3::SQLITE_LOADED_VERSION
        # A writer waits this long for another connection's write lock instead of failing at once; the driver's
        # Ruby-level handler sleeps, so under the fiber scheduler the wait yields to the other fibers.
        BUSY_TIMEOUT_MS = 5_000
        JOURNAL_MODE_SQL = "PRAGMA journal_mode"
        USE_WAL_SQL = "PRAGMA journal_mode = WAL"
        WAL = "wal"
        WAL_RETRY_SECONDS = 0.01

        # prepared_statements: lands in settings and is dropped here; the driver already caches its statements.
        def self.connect(time_zone: nil, **settings)
          path = settings.fetch(:database)
          database = open_database(path)
          configure(database, path)
          new(database, time_zone: time_zone)
        end

        def self.open_database(path)
          database = SQLite3::Database.new(path, results_as_hash: false)
          database.extended_result_codes = true
          database
        rescue SQLite3::Exception => e
          Failure.raise_connection_failed(e)
        end

        def self.configure(database, path)
          database.busy_handler_timeout = BUSY_TIMEOUT_MS
          database.execute("PRAGMA foreign_keys = ON")
          use_wal(database) unless MEMORY_PATHS.include?(path)
        rescue SQLite3::Exception => e
          Failure.raise_connection_failed(e)
        end

        # WAL stays in the file, so only the first connection switches it. Switching takes a lock the busy handler does
        # not wait for, so a busy switch (two processes opening a new file) is retried here until the busy timeout.
        def self.use_wal(database, deadline = monotonic + (BUSY_TIMEOUT_MS / 1000.0))
          return if database.get_first_value(JOURNAL_MODE_SQL) == WAL

          database.execute(USE_WAL_SQL)
        rescue SQLite3::BusyException
          raise if monotonic > deadline

          sleep(WAL_RETRY_SECONDS)
          retry
        end

        def self.monotonic
          Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end

        def initialize(database, time_zone: nil)
          @database = database
          @statements = StatementCache.new(database)
          @time_zone = time_zone
          @time_decoder = Decoder.time_decoder(time_zone)
        end

        def dialect
          Dialects::Sqlite::INSTANCE
        end

        def select(sql, binds = EMPTY_BINDS, decoders: nil, &block)
          decoders = Adapters.active_decoders(decoders)
          return collect_rows(sql, binds, decoders) unless block

          each_row(sql, binds, decoders, &block)
          nil
        end

        # One column as a flat Array: the first value of each row, without copying the row to decode it.
        def select_column(sql, binds = EMPTY_BINDS, decoder: nil)
          values = []
          run_statement(sql, binds) { |statement| step_rows(statement, nil) { values << it[0] } }
          decoder ? Adapters.decode_column!(values, decoder, @time_decoder) : values
        end

        # The column names come with the rows, so the caller needs no second round trip to learn them.
        def select_with_columns(sql, binds = EMPTY_BINDS)
          columns = nil
          rows = []
          run_statement(sql, binds) do |statement|
            columns = statement.columns.map(&:to_sym).freeze
            step_rows(statement, nil) { rows << it }
          end
          [columns, rows]
        end

        def execute(sql, binds = EMPTY_BINDS)
          each_row(sql, binds, nil) { nil }
          @database.changes
        end

        def insert(sql, binds = EMPTY_BINDS)
          execute(sql, binds)
          @database.last_insert_row_id
        end

        def close
          return if @database.closed?

          @statements.close
          @database.close
        end

        def alive?
          !@database.closed?
        end

        def idle_transaction?
          !@database.transaction_active?
        end

        private

        def collect_rows(sql, binds, decoders)
          rows = []
          each_row(sql, binds, decoders) { rows << it }
          rows
        end

        def each_row(sql, binds, decoders)
          run_statement(sql, binds) { |statement| step_rows(statement, decoders) { yield it } }
        end

        def run_statement(sql, binds)
          statement = nil
          translating_errors do
            statement = @statements.take(sql)
            bind(statement, binds)
            yield statement
          ensure
            @statements.release(sql, statement) if statement
          end
        end

        def step_rows(statement, decoders)
          while (row = statement.step)
            yield decoders ? Adapters.decode_row(row, decoders, @time_decoder) : row
          end
        end

        def bind(statement, binds)
          binds.each_with_index { |value, index| statement.bind_param(index + 1, Decoder.encode(value, @time_zone)) }
        end

        def translating_errors
          yield
        rescue SQLite3::Exception => e
          Failure.raise_for(ErrorTranslation.error_class(e))
        end
      end
    end
  end
end
