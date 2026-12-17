# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # One JOIN of the query: its kind, the joined table, the name it is known by (the table, or `as:`), its ON and
      # its target, the object that checks and decodes the joined columns (nil for the pool). A cross join has no ON.
      Join = Data.define(:kind, :table, :alias, :condition, :target)
      Join::SQL = {
        inner: " INNER JOIN ",
        left: " LEFT OUTER JOIN ",
        right: " RIGHT OUTER JOIN ",
        full: " FULL OUTER JOIN ",
        cross: " CROSS JOIN "
      }.freeze
    end
  end
end
