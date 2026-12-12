# frozen_string_literal: true

module Boto
  module Migration
    module Dsl
      # Where the explicit up { } and down { } blocks run; they only get execute for raw SQL.
      class RawContext
        def initialize(pool)
          @pool = pool
        end

        def execute(sql)
          @pool.execute(sql)
        end
      end
    end
  end
end
