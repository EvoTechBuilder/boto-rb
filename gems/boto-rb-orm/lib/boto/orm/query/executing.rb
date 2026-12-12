# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # The finals: each one hands this query to the executor injected by the Repository (or the pool).
      module Executing
        def all(**options)
          executor!.all(self, **options)
        end

        def first(**options)
          executor!.first(limit(1), **options)
        end

        def count
          executor!.count(self)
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
