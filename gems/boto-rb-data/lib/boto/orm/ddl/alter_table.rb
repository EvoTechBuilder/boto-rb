# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      # The `t` of alter_table: only add_foreign_key, which hands each call to the Ddl with the table.
      class AlterTable
        def initialize(ddl, table)
          @ddl = ddl
          @table = table
        end

        def add_foreign_key(column, target, **options)
          @ddl.add_foreign_key(@table, column, target, **options)
        end
      end
    end
  end
end
