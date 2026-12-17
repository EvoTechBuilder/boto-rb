# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # One item of ORDER BY: a column name or an Expression::Aggregate (`query[:total].sum`), and its direction.
      Order = Data.define(:column_name, :direction_sql) do
        # The same column in the other direction: `last` reads the rows of an order backwards.
        def reversed
          reversed_sql = Order::REVERSED.fetch(direction_sql) { raise ArgumentError, "cannot reverse #{direction_sql}" }
          with(direction_sql: reversed_sql)
        end
      end
      Order::ASCENDING = " ASC"
      Order::DESCENDING = " DESC"
      Order::REVERSED = { Order::ASCENDING => Order::DESCENDING, Order::DESCENDING => Order::ASCENDING }.freeze
    end
  end
end
