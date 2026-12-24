# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # The writes of the store. Identifiers are quoted by the dialect and every value goes in as a bind.
        class Statements
          ON_CONFLICT_SQL = " ON CONFLICT DO NOTHING"

          def initialize(pool)
            @pool = pool
            @dialect = pool.dialect
          end

          def insert(table, row)
            @pool.execute(insert_sql(table, row.keys), row.values)
          end

          # False when the key is taken: another gateway worker inserted the row first.
          def insert_new(table, row)
            @pool.execute("#{insert_sql(table, row.keys)}#{ON_CONFLICT_SQL}", row.values).positive?
          end

          # Returns the rows changed. Summed columns add to the stored value (a NULL counts as 0); the others take
          # the new one.
          def update(table, key, values, summed: [])
            binds = []
            assignments = values.map { |column, value| assignment(column, value, summed, binds) }
            conditions = key.map { |column, value| condition(column, value, binds) }
            sql = "UPDATE #{quote(table)} SET #{assignments.join(', ')} WHERE #{conditions.join(' AND ')}"
            @pool.execute(sql, binds)
          end

          # One UPDATE, so the check and the write are atomic: the row changes only while its time column is empty or
          # older than the given time.
          def update_if_older(table, key, values, column:, time:)
            guarded_update(table, key, values) do |binds|
              "#{quote(column)} IS NULL OR #{quote(column)} < #{bind(binds, time)}"
            end
          end

          # The same, for a row whose time column is at or after the given time.
          def update_if_recent(table, key, values, column:, time:)
            guarded_update(table, key, values) { |binds| "#{quote(column)} >= #{bind(binds, time)}" }
          end

          private

          def guarded_update(table, key, values)
            binds = []
            assignments = values.map { |name, value| assignment(name, value, [], binds) }
            conditions = key.map { |name, value| condition(name, value, binds) }
            guard = yield(binds)
            sql = "UPDATE #{quote(table)} SET #{assignments.join(', ')} WHERE #{conditions.join(' AND ')}"
            @pool.execute("#{sql} AND (#{guard})", binds)
          end

          def insert_sql(table, columns)
            names = columns.map { quote(it) }.join(", ")
            marks = columns.each_index.map { @dialect.placeholder(it + 1) }.join(", ")
            "INSERT INTO #{quote(table)} (#{names}) VALUES (#{marks})"
          end

          def assignment(column, value, summed, binds)
            name = quote(column)
            return "#{name} = #{bind(binds, value)}" unless summed.include?(column)

            "#{name} = COALESCE(#{name}, 0) + #{bind(binds, value)}"
          end

          # `where` with nil matches IS NULL, as the store always meant it (the series labels can be null).
          def condition(column, value, binds)
            return "#{quote(column)} IS NULL" if value.nil?

            "#{quote(column)} = #{bind(binds, value)}"
          end

          def bind(binds, value)
            binds << value
            @dialect.placeholder(binds.size)
          end

          def quote(name) = @dialect.quote(name)
        end
      end
    end
  end
end
