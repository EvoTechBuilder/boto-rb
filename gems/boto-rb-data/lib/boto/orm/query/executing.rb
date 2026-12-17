# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # The finals: each one hands this query to the executor injected by the Repository (or the pool).
      module Executing
        def all(**)
          executor!.all(self, **)
        end

        def first(**)
          executor!.first(limit(1), **)
        end

        def count
          executor!.count(self)
        end

        # One name gives a flat Array; several give one Array per row, in the order of the names.
        def values(*names)
          raise ArgumentError, "values needs at least one column" if names.empty?

          rows = executor!.values(select(*names))
          names.size == 1 ? rows.map(&:first) : rows
        end

        def exists?
          executor!.exists?(self)
        end

        def delete
          require_where!("delete")
          executor!.delete(self)
        end

        def update(**values)
          require_update!(values)
          executor!.update(self, values)
        end

        private

        def executor!
          return @executor unless @executor.nil?

          raise Error, "this query has no executor"
        end
      end
    end
  end
end
