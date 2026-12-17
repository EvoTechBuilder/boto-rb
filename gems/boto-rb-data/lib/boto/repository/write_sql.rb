# frozen_string_literal: true

module Boto
  class Repository
    # The INSERT and UPDATE text for a list of column names. Identifiers are quoted and values are placeholders, so a
    # value never reaches the SQL. Called once per shape, when its statement is first compiled.
    module WriteSql
      COMMA = ", "
      ID = :id
      DEFAULT_VALUES = " DEFAULT VALUES"
      VALUES_ALIAS = "v"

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

      # PostgreSQL: one UPDATE for row_count rows of one shape. The VALUES list holds the id and the new values of each
      # row; the casts give every bind its column type, so a NULL keeps the type the join needs.
      def update_from(dialect, table, names, types, row_count)
        columns = [ID, *names]
        tuples = Array.new(row_count) { |row| "(#{cast_placeholders(dialect, columns, types, row * columns.size)})" }
        target = dialect.quote(table)
        source = dialect.quote(VALUES_ALIAS)
        assignments = names.map { "#{dialect.quote(it)} = #{source}.#{dialect.quote(it)}" }
        "UPDATE #{target} SET #{assignments.join(COMMA)} FROM (VALUES #{tuples.join(COMMA)}) " \
          "AS #{source} (#{quoted_list(dialect, columns)}) " \
          "WHERE #{target}.#{dialect.quote(ID)} = #{source}.#{dialect.quote(ID)}"
      end

      # One VALUES tuple per row, with the binds numbered row after row, so a whole batch is one statement.
      def insert_rows(dialect, table, names, row_count)
        columns = names.map { dialect.quote(it) }.join(COMMA)
        tuples = Array.new(row_count) { |row| "(#{placeholders(dialect, names.size, row * names.size)})" }
        "INSERT INTO #{dialect.quote(table)} (#{columns}) VALUES #{tuples.join(COMMA)}"
      end

      # The conflict target is the unique key; the SET takes each updated column from the row being inserted. The
      # same syntax runs on SQLite and PostgreSQL. returning: the columns to read back (PostgreSQL, one row).
      def upsert(dialect, table, names, row_count, conflict:, update:, returning: nil)
        assignments = update.map { "#{dialect.quote(it)} = excluded.#{dialect.quote(it)}" }.join(COMMA)
        sql = "#{insert_rows(dialect, table, names, row_count)} " \
              "ON CONFLICT (#{quoted_list(dialect, conflict)}) DO UPDATE SET #{assignments}"
        returning ? "#{sql} RETURNING #{quoted_list(dialect, returning)}" : sql
      end

      def delete_ids(dialect, table, id_count)
        "DELETE FROM #{dialect.quote(table)} WHERE #{dialect.quote(ID)} IN (#{placeholders(dialect, id_count, 0)})"
      end

      # The placeholders of count binds, after the ones already used: offset is how many came before.
      def placeholders(dialect, count, offset)
        Array.new(count) { dialect.placeholder(offset + it + 1) }.join(COMMA)
      end

      # Each bind takes the cast of its column: "$1::bigint", from the db_type the schema reported.
      def cast_placeholders(dialect, columns, types, offset)
        columns.each_index.map { "#{dialect.placeholder(offset + it + 1)}::#{types.fetch(columns[it])}" }.join(COMMA)
      end

      def quoted_list(dialect, names) = names.map { dialect.quote(it) }.join(COMMA)

      def insert_values(dialect, names)
        return DEFAULT_VALUES if names.empty?

        columns = names.map { dialect.quote(it) }.join(COMMA)
        placeholders = names.each_index.map { dialect.placeholder(it + 1) }.join(COMMA)
        " (#{columns}) VALUES (#{placeholders})"
      end
    end
  end
end
