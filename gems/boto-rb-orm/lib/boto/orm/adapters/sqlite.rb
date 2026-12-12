# frozen_string_literal: true

require "sqlite3"

module Boto
  module Orm
    module Adapters
      # One SQLite connection. Rows come out as Arrays in column order; the pool (task 7) decides how many exist.
      class Sqlite
        MEMORY_PATHS = ["", ":memory:"].freeze

        def self.connect(settings)
          path = settings.fetch(:database)
          database = open_database(path)
          configure(database, path)
          new(database)
        end

        def self.open_database(path)
          database = SQLite3::Database.new(path, results_as_hash: false)
          database.extended_result_codes = true
          database
        rescue SQLite3::Exception => e
          Failure.raise_connection_failed(e)
        end

        def self.configure(database, path)
          database.execute("PRAGMA foreign_keys = ON")
          database.execute("PRAGMA journal_mode = WAL") unless MEMORY_PATHS.include?(path)
        rescue SQLite3::Exception => e
          Failure.raise_connection_failed(e)
        end

        def initialize(database)
          @database = database
          @statements = StatementCache.new(database)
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

        private

        def collect_rows(sql, binds, decoders)
          rows = []
          each_row(sql, binds, decoders) { rows << _1 }
          rows
        end

        def each_row(sql, binds, decoders)
          statement = nil
          translating_errors do
            statement = @statements.take(sql)
            bind(statement, binds)
            while (row = statement.step)
              yield decoders ? Adapters.decode_row(row, decoders) : row
            end
          ensure
            @statements.release(sql, statement) if statement
          end
        end

        def bind(statement, binds)
          binds.each_with_index { |value, index| statement.bind_param(index + 1, Decoder.encode(value)) }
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
