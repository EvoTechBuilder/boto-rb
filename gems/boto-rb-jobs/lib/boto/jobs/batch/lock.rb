# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # The row lock a read takes on PostgreSQL. SQLite has none: its transaction takes the write lock at BEGIN.
      module Lock
        SUFFIX = { postgres: " FOR UPDATE", sqlite: "" }.freeze

        module_function

        def suffix(pool) = SUFFIX.fetch(pool.dialect.name)
      end
    end
  end
end
