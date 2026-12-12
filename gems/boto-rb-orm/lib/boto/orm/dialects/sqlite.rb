# frozen_string_literal: true

module Boto
  module Orm
    module Dialects
      # SQLite dialect: pure SQL, no connection. Use Sqlite::INSTANCE.
      class Sqlite
        include Common

        QUESTION_MARK = "?"
        # SQLite only runs serializable transactions, so no level needs SQL of its own.
        ISOLATION_SQL = { read_committed: nil, repeatable_read: nil, serializable: nil }.freeze
        # LIKE is already case-insensitive for ASCII in SQLite, so ilike is the same expression.
        LIKE_KEYWORD = "LIKE"

        def name
          :sqlite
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
