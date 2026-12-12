# frozen_string_literal: true

module Boto
  class Repository
    # The INSERT and UPDATE text for a list of column names. Identifiers are quoted and values are placeholders, so a
    # value never reaches the SQL. Called once per shape, when its statement is first compiled.
    module WriteSql
      COMMA = ", "
      ID = :id
      DEFAULT_VALUES = " DEFAULT VALUES"

      module_function

      # returning: true on PostgreSQL, where the id comes back in the same statement, with or without columns.
      def insert(dialect, table, names, returning:)
        sql = +"INSERT INTO #{dialect.quote(table)}"
        sql << insert_values(dialect, names)
        returning ? sql << " RETURNING #{dialect.quote(ID)}" : sql
      end

      # The id is the last bind, after the values of the SET list.
      def update(dialect, table, names)
        assignments = names.each_index.map { "#{dialect.quote(names[_1])} = #{dialect.placeholder(_1 + 1)}" }
        id_placeholder = dialect.placeholder(names.size + 1)
        "UPDATE #{dialect.quote(table)} SET #{assignments.join(COMMA)} WHERE #{dialect.quote(ID)} = #{id_placeholder}"
      end

      def insert_values(dialect, names)
        return DEFAULT_VALUES if names.empty?

        columns = names.map { dialect.quote(_1) }.join(COMMA)
        placeholders = names.each_index.map { dialect.placeholder(_1 + 1) }.join(COMMA)
        " (#{columns}) VALUES (#{placeholders})"
      end
    end
  end
end
