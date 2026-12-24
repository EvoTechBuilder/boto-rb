# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # Runs the reads of the store and returns Hashes with Symbol keys. SQLite hands the time columns back as text;
        # the Orm's datetime decoder turns them into the Time that Postgres already gives.
        class Reader
          TIME_COLUMNS = %i[received_at started_at minute first_at last_at last_seen_at seen_at snapshot_at
                            created_at].freeze
          FOR_UPDATE_SQL = " FOR UPDATE"
          NO_LOCK_SQL = ""
          NO_BINDS = [].freeze

          def initialize(pool)
            @pool = pool
            @time_decoder = Boto::Orm::Decoder.for(:datetime, pool.dialect.name)
            # SQLite has no row locks: its writes are serialized by the transaction, so the lock is only for Postgres.
            @lock_sql = pool.dialect.name == :postgres ? FOR_UPDATE_SQL : NO_LOCK_SQL
          end

          def query(table) = @pool.query(table)

          def all(query)
            rows(*query.to_sql)
          end

          def first(query)
            all(query.limit(1)).first
          end

          def locked_first(query)
            sql, binds = query.limit(1).to_sql
            rows("#{sql}#{@lock_sql}", binds).first
          end

          def rows(sql, binds = NO_BINDS)
            columns, values = @pool.select_with_columns(sql, binds)
            values.map { |row| hash_of(columns, row) }
          end

          private

          def hash_of(columns, row)
            columns.zip(row).to_h { |name, value| [name, decode(name, value)] }
          end

          def decode(name, value)
            return value unless @time_decoder && value && TIME_COLUMNS.include?(name)

            @time_decoder.call(value)
          end
        end
      end
    end
  end
end
