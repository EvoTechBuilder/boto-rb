# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      # An index the DDL creates. The names follow the migrations' convention, so add and drop agree on them.
      class IndexDef < Data.define(:table, :name, :columns, :unique)
        def self.for_column(table, column)
          new(table: table, name: "#{table}_#{column}_index", columns: [column], unique: false)
        end

        # SQLite cannot add a UNIQUE column, so ADD COLUMN gets this unique index instead.
        def self.key_for_column(table, column)
          new(table: table, name: "#{table}_#{column}_key", columns: [column], unique: true)
        end
      end
    end
  end
end
