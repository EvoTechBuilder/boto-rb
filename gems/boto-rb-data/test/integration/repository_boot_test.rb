# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

module RepositoryBootShop
  Thing = Data.define(:id, :price)

  class ThingRepository < Boto::Repository
    entity Thing
    table :things
  end
end

class RepositoryBootIntegrationTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "shop.sqlite3")
  end

  def teardown
    @app&.stop
    FileUtils.remove_entry(@dir)
  end

  def test_boot_fails_when_a_repository_column_is_missing
    create_things_table("CREATE TABLE things (id INTEGER PRIMARY KEY)")
    @app = app_with_database

    error = assert_raises(Boto::App::BootError) { @app.start }

    assert_includes error.message, %(column "price" of RepositoryBootShop::Thing is missing in table things)
    refute Boto::Database::Connections.registered?(RepositoryBootShop)
  end

  def test_boot_succeeds_when_the_table_matches_the_entity
    create_things_table("CREATE TABLE things (id INTEGER PRIMARY KEY, price REAL)")
    @app = app_with_database

    @app.start

    assert Boto::Database::Connections.registered?(RepositoryBootShop)
    assert_nil RepositoryBootShop::ThingRepository.find(1)
  end

  private

  def create_things_table(sql)
    pool = Boto::Orm.connect("sqlite://#{@path}")
    pool.execute(sql)
    pool.disconnect
  end

  def app_with_database
    FileUtils.mkdir_p(File.join(@dir, "config"))
    File.write(File.join(@dir, "config", "database.yml"), "test:\n  url: \"sqlite://#{@path}\"\n")
    config = Boto::Configuration.new(env_name: "test", project_dir: @dir).declare_plugin(:database)
    Boto::App.new(namespace: RepositoryBootShop, plugins: config.plugins, env_name: "test",
                  error_output: StringIO.new)
  end
end
