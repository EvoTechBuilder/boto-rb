# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # One item of ORDER BY: the resolved column name and its direction SQL.
      Order = Data.define(:column_name, :direction_sql)
      Order::ASCENDING = " ASC"
      Order::DESCENDING = " DESC"
    end
  end
end
