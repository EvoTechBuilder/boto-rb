# frozen_string_literal: true

module Boto
  module Orm
    class Query
      class Compiler
        # The JOINs of the FROM and the qualification of column names once a join is in the query. Without joins, a
        # name is written as before: column_sql is quote(name), and nothing here runs.
        module Joins
          # The SQL of a column name, qualified by its table (or the alias of a join) when the query has joins.
          def column_sql(name)
            return quote(name) if name.is_a?(Symbol) && @clauses.joins.empty?
            return qualified_sql(@query.table, name) unless name.is_a?(Qualified)

            check_member!(check_alias!(name.table), name.column)
            qualified_sql(name.table, name.column)
          end

          private

          def qualified_sql(table, column)
            "#{quote(table)}#{Keywords::DOT_SQL}#{quote(column)}"
          end

          def write_joins
            return if @clauses.joins.empty?

            @clauses.joins.size.times { write_join(it) }
            @visible_joins = nil
          end

          # The ON sees its own alias and the earlier joins, so a later join's alias is refused there.
          def write_join(index)
            join = @clauses.joins[index]
            @visible_joins = index + 1
            @buffer << Join::SQL.fetch(join.kind) << quote(join.table)
            write_join_alias(join)
            write_join_condition(join)
          end

          def write_join_alias(join)
            return if join.alias == join.table

            @buffer << Keywords::AS_KEYWORD << quote(join.alias)
          end

          def write_join_condition(join)
            return if join.condition.nil?

            @buffer << Keywords::JOIN_ON_KEYWORD
            join.condition.write_to(self)
          end

          # The join that names the table, nil for the query's own table.
          def check_alias!(table)
            return if table == @query.table

            visible_joins.find { it.alias == table } ||
              raise(ArgumentError, "#{table} is not a table of this query: join it before naming its columns")
          end

          # Only a joined repository checks its columns: the query's own table was checked when it was named.
          def check_member!(join, column)
            join&.target&.member(column)
          end

          def visible_joins
            return @clauses.joins if @visible_joins.nil?

            @clauses.joins.first(@visible_joins)
          end
        end
      end
    end
  end
end
