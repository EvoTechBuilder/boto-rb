# frozen_string_literal: true

require "pg"

module Boto
  module Orm
    module Adapters
      # One PostgreSQL connection. Rows come out as Arrays in column order; the pool (task 7) decides how many exist.
      class Postgres
        def self.connect(time_zone: nil, **settings)
          connection = open_connection(settings)
          connection.type_map_for_results = TypeMaps.results(connection, time_zone)
          connection.type_map_for_queries = TypeMaps.queries(connection)
          new(connection, time_zone: time_zone)
        end

        def self.open_connection(settings)
          PG.connect(settings.key?(:url) ? settings.fetch(:url) : settings)
        rescue PG::Error => e
          Failure.raise_connection_failed(e)
        end

        def initialize(connection, time_zone: nil)
          @connection = connection
          @time_zone = time_zone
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
            result = @connection.exec_params(sql, encode_binds(binds))
            yield result
          ensure
            result&.clear
          end
        end

        # The type map encodes Time, Date and BigDecimal; Hash and Array need the JSON text here, and a Time needs it
        # only when there is a write zone (its clock is the zone's, not the one the driver writes).
        def encode_binds(binds)
          return binds unless binds.any? { by_hand?(it) }

          binds.map { by_hand?(it) ? Decoder.encode(it, @time_zone) : it }
        end

        def by_hand?(value)
          value.is_a?(Hash) || value.is_a?(Array) || (@time_zone && value.is_a?(Time))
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
