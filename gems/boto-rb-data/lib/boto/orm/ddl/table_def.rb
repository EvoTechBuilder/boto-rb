# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      # What create_table collected: the columns, the composite key (nil when there is none), the foreign keys
      # and the explicit indexes. The indexes of column index: true are derived by the generator.
      TableDef = Data.define(:name, :columns, :composite_key, :foreign_keys, :indexes)
    end
  end
end
