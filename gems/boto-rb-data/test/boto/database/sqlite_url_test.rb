# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class SqliteUrlTest < Minitest::Test
  def test_relative_path_is_anchored_to_the_project_dir
    assert_equal "sqlite:///app/db/test.sqlite3",
                 Boto::Database::SqliteUrl.anchor("sqlite://db/test.sqlite3", "/app")
  end

  def test_absolute_path_is_kept
    assert_equal "sqlite:///var/data/x.db", Boto::Database::SqliteUrl.anchor("sqlite:///var/data/x.db", "/app")
  end

  def test_memory_database_is_kept
    assert_equal "sqlite::memory:", Boto::Database::SqliteUrl.anchor("sqlite::memory:", "/app")
  end

  def test_other_schemes_are_kept
    assert_equal "postgres://db/shop", Boto::Database::SqliteUrl.anchor("postgres://db/shop", "/app")
  end

  def test_without_project_dir_the_url_is_kept
    assert_equal "sqlite://db/test.sqlite3", Boto::Database::SqliteUrl.anchor("sqlite://db/test.sqlite3", nil)
  end

  def test_from_path_builds_the_file_url_and_the_memory_url
    assert_equal "sqlite://db/x.sqlite3", Boto::Database::SqliteUrl.from_path("db/x.sqlite3")
    assert_equal "sqlite:///var/x.db", Boto::Database::SqliteUrl.from_path("/var/x.db")
    assert_equal "sqlite::memory:", Boto::Database::SqliteUrl.from_path(":memory:")
  end

  def test_prepare_creates_the_folder_of_the_file
    Dir.mktmpdir do |dir|
      file = File.join(dir, "db", "nested", "test.sqlite3")

      Boto::Database::SqliteUrl.prepare("sqlite://#{file}")

      assert File.directory?(File.dirname(file))
    end
  end

  def test_prepare_ignores_targets_that_are_not_sqlite_urls
    Dir.mktmpdir do |dir|
      Boto::Database::SqliteUrl.prepare({ adapter: "sqlite", database: File.join(dir, "x", "y.db") })

      refute File.exist?(File.join(dir, "x"))
    end
  end
end
