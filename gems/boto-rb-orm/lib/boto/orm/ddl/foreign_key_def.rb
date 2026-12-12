# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      # The column of this table that references the id of the target table.
      ForeignKeyDef = Data.define(:column, :target, :on_delete)
    end
  end
end
