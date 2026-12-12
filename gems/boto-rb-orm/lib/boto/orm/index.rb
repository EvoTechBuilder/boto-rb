# frozen_string_literal: true

module Boto
  module Orm
    # An index as the database reports it: its columns in key order, as Symbols.
    Index = Data.define(:name, :columns, :unique)
  end
end
