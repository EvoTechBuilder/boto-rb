# frozen_string_literal: true

module Boto
  module Orm
    module Adapters
      class Sqlite
        # A statement is taken out of the cache while it runs, so a nested call with the same SQL prepares its own.
        class StatementCache
          LIMIT = 256

          def initialize(database)
            @database = database
            @statements = {}
          end

          def take(sql)
            @statements.delete(sql) || @database.prepare(sql)
          end

          def release(sql, statement)
            statement.reset!
            return statement.close if @statements.size >= LIMIT || @statements.key?(sql)

            @statements[sql] = statement
          end

          def close
            @statements.each_value(&:close)
            @statements.clear
          end
        end
      end
    end
  end
end
