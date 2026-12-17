# frozen_string_literal: true

module Boto
  module Orm
    module Dialects
      # PostgreSQL dialect: pure SQL, no connection. Use Postgres::INSTANCE.
      class Postgres
        include Common

        # The column types are strict: a varchar(n) or numeric(p, s) column refuses values beyond its limits.
        ENFORCES = %i[not_null type varchar_length numeric_precision].freeze
        # The protocol counts the binds of a statement in 16 bits.
        MAX_BINDS = 65_535
        PLACEHOLDER_LIMIT = 256
        # Built at load time so the binds up to PLACEHOLDER_LIMIT never allocate.
        PLACEHOLDERS = Array.new(PLACEHOLDER_LIMIT) { "$#{it + 1}".freeze }.freeze
        ISOLATION_SQL = {
          read_committed: "SET TRANSACTION ISOLATION LEVEL READ COMMITTED",
          repeatable_read: "SET TRANSACTION ISOLATION LEVEL REPEATABLE READ",
          serializable: "SET TRANSACTION ISOLATION LEVEL SERIALIZABLE"
        }.freeze

        def name
          :postgres
        end

        def returning?
          true
        end

        def like(column_sql, placeholder_sql)
          like_sql("LIKE", column_sql, placeholder_sql)
        end

        def ilike(column_sql, placeholder_sql)
          like_sql("ILIKE", column_sql, placeholder_sql)
        end

        INSTANCE = new.freeze

        private

        def bind_placeholder(index)
          return PLACEHOLDERS.fetch(index - 1) if index <= PLACEHOLDER_LIMIT

          "$#{index}".freeze
        end
      end
    end
  end
end
