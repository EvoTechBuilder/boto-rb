# frozen_string_literal: true

# Reads what the tests check from a pool's schema, as the Orm reports it: each column as a hash of its fields.
module SchemaProbe
  module_function

  def table?(pool, table)
    pool.schema.tables.include?(table)
  end

  def columns(pool, table)
    pool.schema.columns(table).to_h { [_1.name, _1.to_h] }
  end

  def column_info(pool, table, column)
    columns(pool, table).fetch(column)
  end

  def column?(pool, table, column)
    columns(pool, table).key?(column)
  end

  def index(pool, table, name)
    pool.schema.indexes(table).find { _1.name == name }
  end

  def foreign_key(pool, table)
    pool.schema.foreign_keys(table).first&.to_h
  end
end
