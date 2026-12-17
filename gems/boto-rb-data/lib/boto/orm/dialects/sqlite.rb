# frozen_string_literal: true

module Boto
  module Orm
    module Dialects
      # SQLite dialect: pure SQL, no connection. Use Sqlite::INSTANCE.
      class Sqlite
        include Common

        QUESTION_MARK = "?"
        # Type affinity lets any value into any column, and the length and precision of a column are not enforced.
        ENFORCES = %i[not_null].freeze
        # The default SQLITE_MAX_VARIABLE_NUMBER of SQLite 3.32 and later.
        MAX_BINDS = 32_766
        # SQLite only runs serializable transactions, so no level needs SQL of its own.
        ISOLATION_SQL = { read_committed: nil, repeatable_read: nil, serializable: nil }.freeze
        # LIKE is already case-insensitive for ASCII in SQLite, so ilike is the same expression.
        LIKE_KEYWORD = "LIKE"

        BEGIN_IMMEDIATE_SQL = "BEGIN IMMEDIATE"

        def name
          :sqlite
        end

        # Takes the write lock at BEGIN: a deferred transaction that reads and then writes cannot wait for the lock
        # (SQLite answers busy at once to avoid a deadlock), while one that takes it up front waits the busy timeout.
        def begin_sql
          BEGIN_IMMEDIATE_SQL
        end

        def returning?
          false
        end

        def like(column_sql, placeholder_sql)
          like_sql(LIKE_KEYWORD, column_sql, placeholder_sql)
        end

        def ilike(column_sql, placeholder_sql)
          like(column_sql, placeholder_sql)
        end

        INSTANCE = new.freeze

        private

        def bind_placeholder(_index)
          QUESTION_MARK
        end
      end
    end
  end
end
