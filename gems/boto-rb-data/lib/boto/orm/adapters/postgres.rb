# frozen_string_literal: true

require "pg"

module Boto
  module Orm
    module Adapters
      # One PostgreSQL connection. Rows come out as Arrays in column order; the pool (task 7) decides how many exist.
      class Postgres
        def self.connect(time_zone: nil, prepared_statements: true, **settings)
          connection = open_connection(settings)
          connection.type_map_for_results = TypeMaps.results(connection, time_zone)
          connection.type_map_for_queries = TypeMaps.queries(connection, time_zone)
          new(connection, statements: prepared_statements ? StatementCache.new(connection) : nil)
        end

        def self.open_connection(settings)
          PG.connect(settings.key?(:url) ? settings.fetch(:url) : settings)
        rescue PG::Error => e
          Failure.raise_connection_failed(e)
        end

        def initialize(connection, statements: nil)
          @connection = connection
          @statements = statements
        end

        def dialect
          Dialects::Postgres::INSTANCE
        end

        def select(sql, binds = EMPTY_BINDS, decoders: nil, &block)
          decoders = Adapters.active_decoders(decoders)
          return collect_rows(sql, binds, decoders) unless block

          each_row(sql, binds, decoders, &block)
          nil
        end

        # One column as a flat Array, which the driver builds without an Array per row.
        def select_column(sql, binds = EMPTY_BINDS, decoder: nil)
          values = with_result(sql, binds) { it.column_values(0) }
          decoder ? Adapters.decode_column!(values, decoder) : values
        end

        # The names come from the result itself, so the caller needs no second round trip to learn them.
        def select_with_columns(sql, binds = EMPTY_BINDS)
          columns = nil
          rows = []
          with_result(sql, binds) do |result|
            columns = result.fields.map(&:to_sym).freeze
            result.each_row { rows << it }
          end
          [columns, rows]
        end

        def execute(sql, binds = EMPTY_BINDS)
          with_result(sql, binds, &:cmd_tuples)
        end

        def insert(sql, binds = EMPTY_BINDS)
          with_result(sql, binds) { |result| result.ntuples.zero? ? nil : result.getvalue(0, 0).to_i }
        end

        def close
          @connection.close unless @connection.finished?
        end

        def alive?
          !@connection.finished? && @connection.status == PG::CONNECTION_OK
        end

        def idle_transaction?
          @connection.transaction_status == PG::PQTRANS_IDLE
        end

        private

        def collect_rows(sql, binds, decoders)
          rows = []
          each_row(sql, binds, decoders) { rows << it }
          rows
        end

        def each_row(sql, binds, decoders)
          with_result(sql, binds) do |result|
            result.each_row { |row| yield decoders ? Adapters.decode_row(row, decoders) : row }
          end
        end

        # The result is cleared at the end so the connection does not keep the rows.
        def with_result(sql, binds)
          result = nil
          translating_errors do
            result = run(sql, encode_binds(binds))
            yield result
          ensure
            result&.clear
          end
        end

        # A SQL is prepared from its second run on; the first one goes as plain text.
        def run(sql, binds)
          name = @statements&.name_for(sql)
          name ? exec_prepared(sql, name, binds) : @connection.exec_params(sql, binds)
        end

        # A plan cached before an ALTER fails (0A000). Inside a transaction the server aborted it: no retry there.
        def exec_prepared(sql, name, binds)
          @connection.exec_prepared(name, binds)
        rescue PG::FeatureNotSupported => e
          @statements.forget(sql)
          raise e unless @connection.transaction_status == PG::PQTRANS_IDLE

          @connection.exec_params(sql, binds)
        end

        # The type map encodes Time (in the write zone), Date and BigDecimal; only Hash and Array need JSON text here.
        def encode_binds(binds)
          return binds unless binds.any? { structured?(it) }

          binds.map { structured?(it) ? Decoder.encode(it) : it }
        end

        def structured?(value)
          value.is_a?(Hash) || value.is_a?(Array)
        end

        def translating_errors
          yield
        rescue PG::Error => e
          Failure.raise_for(ErrorTranslation.error_class(e))
        end
      end
    end
  end
end
