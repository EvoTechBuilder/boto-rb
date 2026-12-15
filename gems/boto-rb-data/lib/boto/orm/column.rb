# frozen_string_literal: true

module Boto
  module Orm
    # One column as the database reports it. type is the logical type (see ColumnType); db_type is the SQL type, in lowercase.
    Column = Data.define(:name, :type, :db_type, :null, :default, :primary_key)
  end
end
