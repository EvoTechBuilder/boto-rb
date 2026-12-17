# frozen_string_literal: true

module Boto
  module Orm
    class Query
      # The fixed SQL of the compiler; values never come from here, they are always binds.
      module Keywords
        COMMA = ", "
        AND_KEYWORD = " AND "
        ALL_COLUMNS = "*"
        SELECT_KEYWORD = "SELECT "
        COUNT_KEYWORD = "SELECT COUNT(*) FROM "
        EXISTS_KEYWORD = "SELECT 1 FROM "
        DELETE_KEYWORD = "DELETE FROM "
        UPDATE_KEYWORD = "UPDATE "
        SET_KEYWORD = " SET "
        ASSIGN_SQL = " = "
        FROM_KEYWORD = " FROM "
        WHERE_KEYWORD = " WHERE "
        ORDER_KEYWORD = " ORDER BY "
        LIMIT_KEYWORD = " LIMIT "
        OFFSET_KEYWORD = " OFFSET "
        DISTINCT_KEYWORD = "DISTINCT "
        GROUP_KEYWORD = " GROUP BY "
        HAVING_KEYWORD = " HAVING "
        COUNT_DISTINCT_KEYWORD = "SELECT COUNT(*) FROM (SELECT DISTINCT "
        DISTINCT_COUNT_END = ") boto_distinct"
        LIMIT_ONE_SQL = " LIMIT 1"
        CALL_OPEN = "("
        CALL_CLOSE = ")"
        DOT_SQL = "."
        ALL_OF_TABLE_SQL = ".*"
        AS_KEYWORD = " AS "
        JOIN_ON_KEYWORD = " ON "
      end
    end
  end
end
