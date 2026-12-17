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
        sql = "INSERT INTO #{dialect.quote(table)}"
        sql << insert_values(dialect, names)
        returning ? sql << " RETURNING #{dialect.quote(ID)}" : sql
      end

      # The id is the last bind, after the values of the SET list. returning: the columns to read back (PostgreSQL).
      def update(dialect, table, names, returning: nil)
        assignments = names.each_index.map { "#{dialect.quote(names[it])} = #{dialect.placeholder(it + 1)}" }
        id_placeholder = dialect.placeholder(names.size + 1)
        sql = "UPDATE #{dialect.quote(table)} SET #{assignments.join(COMMA)} " \
              "WHERE #{dialect.quote(ID)} = #{id_placeholder}"
        returning ? "#{sql} RETURNING #{returning.map { dialect.quote(it) }.join(COMMA)}" : sql
      end

      def insert_values(dialect, names)
        return DEFAULT_VALUES if names.empty?

        columns = names.map { dialect.quote(it) }.join(COMMA)
        placeholders = names.each_index.map { dialect.placeholder(it + 1) }.join(COMMA)
        " (#{columns}) VALUES (#{placeholders})"
      end
    end
  end
end
