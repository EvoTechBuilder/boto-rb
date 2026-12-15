# frozen_string_literal: true

require "test_helper"

class UrlTest < Minitest::Test
  def test_sqlite_memory_forms_use_the_memory_database
    %w[sqlite::memory: sqlite::memory].each do |url|
      target = Boto::Orm::Url.parse(url)

      assert_equal Boto::Orm::Adapters::Sqlite, target.adapter_class
      assert_equal({ database: ":memory:" }, target.settings)
      assert_predicate target, :memory
    end
  end

  def test_sqlite_file_forms_keep_the_path
    { "sqlite:db/app.sqlite3" => "db/app.sqlite3",
      "sqlite://db/app.sqlite3" => "db/app.sqlite3",
      "sqlite:///var/data/app.sqlite3" => "/var/data/app.sqlite3" }.each do |url, path|
      target = Boto::Orm::Url.parse(url)

      assert_equal({ database: path }, target.settings, url)
      refute_predicate target, :memory
    end
  end

  def test_sqlite_without_path_is_refused
    error = assert_raises(ArgumentError) { Boto::Orm::Url.parse("sqlite://") }

    assert_equal "SQLite URL has no database path", error.message
  end

  def test_postgres_schemes_keep_the_whole_url
    %w[postgres://u:p@localhost/app postgresql://localhost/app].each do |url|
      target = Boto::Orm::Url.parse(url)

      assert_equal Boto::Orm::Adapters::Postgres, target.adapter_class
      assert_equal({ url: url }, target.settings)
    end
  end

  def test_mysql_is_refused_with_its_own_message_and_no_url
    %w[mysql://root:secret-pass@db/app mysql2://db/app trilogy://db/app].each do |url|
      error = assert_raises(ArgumentError) { Boto::Orm::Url.parse(url) }

      assert_equal Boto::Orm::Url::MYSQL_MESSAGE, error.message
      refute_includes error.message, "secret-pass"
    end
  end

  def test_unknown_scheme_shows_only_the_scheme
    error = assert_raises(ArgumentError) { Boto::Orm::Url.parse("oracle://admin:secret-pass@host/db") }

    assert_includes error.message, "oracle"
    refute_includes error.message, "secret-pass"
  end

  def test_url_without_scheme_is_refused_without_echoing_it
    error = assert_raises(ArgumentError) { Boto::Orm::Url.parse("secret-pass") }

    refute_includes error.message, "secret-pass"
  end

  def test_connect_forces_one_connection_for_memory
    pool = Boto::Orm.connect(sqlite_url, size: 4)

    assert_equal 1, pool.stats[:size]
  end

  def test_connect_keeps_the_size_for_a_file
    pool = Boto::Orm.connect("sqlite:tmp.sqlite3", size: 4)

    assert_equal 4, pool.stats[:size]
  end

  def test_connect_defaults
    pool = Boto::Orm.connect("sqlite:tmp.sqlite3")

    assert_equal Boto::Orm::DEFAULT_SIZE, pool.stats[:size]
  end

  def test_connect_refuses_invalid_size
    [0, -1, 2.0, nil, "3"].each do |size|
      assert_raises(ArgumentError, size.inspect) { Boto::Orm.connect("sqlite:tmp.sqlite3", size: size) }
    end
  end

  def test_connect_refuses_invalid_checkout_timeout
    [0, -1, "5", nil].each do |timeout|
      assert_raises(ArgumentError, timeout.inspect) do
        Boto::Orm.connect("sqlite:tmp.sqlite3", checkout_timeout: timeout)
      end
    end
  end

  def test_connect_refuses_invalid_size_even_for_memory
    assert_raises(ArgumentError) { Boto::Orm.connect(sqlite_url, size: 0) }
  end

  def test_inspect_masks_the_password
    pool = Boto::Orm.connect("postgres://app:secret-pass@db.internal:5432/app")

    refute_includes pool.inspect, "secret-pass"
    assert_includes pool.inspect, "postgres://app:***@db.internal:5432/app"
  end

  def test_inspect_masks_the_password_in_the_query
    pool = Boto::Orm.connect("postgres://app@db.internal/app?password=secret-pass&sslmode=require")

    refute_includes pool.inspect, "secret-pass"
    assert_includes pool.inspect, "sslmode=require"
  end

  def test_inspect_keeps_a_url_without_password
    pool = Boto::Orm.connect("postgres://app@db.internal/app")

    assert_includes pool.inspect, "postgres://app@db.internal/app"
  end
end
