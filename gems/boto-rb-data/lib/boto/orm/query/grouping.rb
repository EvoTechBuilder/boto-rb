# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # The rules of a grouped query. A grouped row is not an entity, and delete, update and exists? would ignore the
      # having, so the finals that cannot honor a group refuse it before any SQL.
      module Grouping
        # The key of a grouped row: the value of its one group column, or an Array of the values of several.
        def self.key_of(row)
          row.size == 2 ? row.first : row[0...-1]
        end

        def grouped? = !clauses.groups.empty?

        def refuse_grouped!(action)
          return unless grouped?

          raise ArgumentError, "#{action} refuses a grouped query: a grouped row is not an entity"
        end

        # values after group reads group columns only: any other column would not be in the GROUP BY.
        def refuse_values_outside_group!
          return unless grouped?

          outside = clauses.columns.reject { clauses.groups.include?(it) }
          return if outside.empty?

          raise ArgumentError, "values after group takes only group columns, got #{outside.inspect}"
        end
      end
    end
  end
end
