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
        FROM_KEYWORD = " FROM "
        WHERE_KEYWORD = " WHERE "
        ORDER_KEYWORD = " ORDER BY "
        LIMIT_KEYWORD = " LIMIT "
        OFFSET_KEYWORD = " OFFSET "
        LIMIT_ONE_SQL = " LIMIT 1"
      end
    end
  end
end
