# frozen_string_literal: true

require "test_helper"

class OrmUrlTest < Minitest::Test
  def build(url, options = {}) = Boto::Database::OrmUrl.build(url, options)

  def test_sqlite_fields_become_a_file_url
    assert_equal "sqlite://db/x.sqlite3", build(nil, adapter: "sqlite", database: "db/x.sqlite3")
  end

  def test_sqlite_memory_fields_become_the_memory_url
    assert_equal "sqlite::memory:", build(nil, adapter: "sqlite", database: ":memory:")
  end

  def test_sqlite_url_is_kept_without_fields
    assert_equal "sqlite::memory:", build("sqlite::memory:", adapter: "sqlite")
  end

  def test_postgres_fields_become_a_url_with_the_password_escaped
    url = build(nil, adapter: "postgres", host: "db.local", port: 5432, database: "shop", username: "app",
                     password: "s3cret@/x")

    assert_equal "postgres://app:s3cret%40%2Fx@db.local:5432/shop", url
  end

  def test_fields_win_over_the_url_parts
    url = build("postgres://old:pw@old.host/shop", host: "new.host", password: "new")

    assert_equal "postgres://old:new@new.host/shop", url
  end

  def test_postgres_options_become_the_libpq_query
    url = build(nil, adapter: "postgres", host: "h", database: "shop", sslmode: "require", connect_timeout: 5,
                     encoding: "utf8", application_name: "boto", search_path: %w[public app])

    assert_equal "postgres://h/shop?sslmode=require&connect_timeout=5&application_name=boto&client_encoding=utf8" \
                 "&options=-csearch_path%3Dpublic%2Capp",
                 url
  end

  def test_driver_options_are_merged_into_the_query
    url = build(nil, adapter: "postgres", host: "h", database: "shop", driver_options: { "connect_timeout" => 3 })

    assert_equal "postgres://h/shop?connect_timeout=3", url
  end

  def test_prepared_statements_stay_out_of_the_postgres_url
    url = build(nil, adapter: "postgres", host: "h", database: "shop", prepared_statements: false)

    assert_equal "postgres://h/shop", url
  end

  def test_unknown_adapter_url_is_kept_for_the_orm_to_refuse
    assert_equal "mysql2://h/x", build("mysql2://h/x", adapter: "mysql2")
  end
end
