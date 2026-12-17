# frozen_string_literal: true

require "test_helper"

class WriteSqlTest < Minitest::Test
  SQLITE = Boto::Orm::Dialects::Sqlite::INSTANCE
  POSTGRES = Boto::Orm::Dialects::Postgres::INSTANCE

  def test_insert_binds_each_column_with_a_placeholder
    sql = Boto::Repository::WriteSql.insert(SQLITE, :products, %i[name price], returning: false)

    assert_equal "INSERT INTO `products` (`name`, `price`) VALUES (?, ?)", sql
  end

  def test_insert_on_postgres_returns_the_id_with_numbered_placeholders
    sql = Boto::Repository::WriteSql.insert(POSTGRES, :products, %i[name price], returning: true)

    assert_equal 'INSERT INTO "products" ("name", "price") VALUES ($1, $2) RETURNING "id"', sql
  end

  def test_insert_without_columns_uses_default_values_and_still_returns_the_id
    assert_equal 'INSERT INTO "products" DEFAULT VALUES RETURNING "id"',
                 Boto::Repository::WriteSql.insert(POSTGRES, :products, [], returning: true)
    assert_equal "INSERT INTO `products` DEFAULT VALUES", Boto::Repository::WriteSql.insert(SQLITE, :products, [],
                                                                                            returning: false)
  end

  def test_update_puts_the_id_after_the_set_list
    assert_equal "UPDATE `products` SET `name` = ?, `price` = ? WHERE `id` = ?",
                 Boto::Repository::WriteSql.update(SQLITE, :products, %i[name price])
    assert_equal 'UPDATE "products" SET "name" = $1 WHERE "id" = $2',
                 Boto::Repository::WriteSql.update(POSTGRES, :products, %i[name])
  end

  def test_update_on_postgres_returns_the_columns_read_back
    assert_equal 'UPDATE "products" SET "name" = $1 WHERE "id" = $2 RETURNING "id", "name"',
                 Boto::Repository::WriteSql.update(POSTGRES, :products, %i[name], returning: %i[id name])
  end

  def test_an_identifier_with_quotes_is_escaped
    assert_equal 'INSERT INTO "products" ("na""me") VALUES ($1)',
                 Boto::Repository::WriteSql.insert(POSTGRES, :products, [:"na\"me"], returning: false)
    assert_equal "INSERT INTO `products` (`na``me`) VALUES (?)",
                 Boto::Repository::WriteSql.insert(SQLITE, :products, [:"na`me"], returning: false)
  end
end
