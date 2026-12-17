# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # A column of a joined table, `query[:alias, :column]`: written as "alias"."column". The alias is checked by the
      # compiler, which knows which joins come before each part of the SQL.
      Qualified = Data.define(:table, :column)
    end
  end
end
