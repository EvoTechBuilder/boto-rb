# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class AutoPluginsDatabaseTest < Minitest::Test
  def setup
    Boto::AutoPlugins.reset!
    @dir = Dir.mktmpdir("auto-plugin-database")
  end

  def teardown
    FileUtils.remove_entry(@dir)
    Boto::AutoPlugins.reset!
  end

  def test_database_is_turned_on_when_the_project_has_config_database_yml
    FileUtils.mkdir_p(File.join(@dir, "config"))
    File.write(File.join(@dir, "config", "database.yml"), "test:\n  url: \"sqlite::memory:\"\n")

    config = Boto::AutoPlugins.apply(Boto::Configuration.new(env_name: "test"), @dir)

    assert config.declared?(:database)
  end

  def test_database_stays_off_without_the_file
    config = Boto::AutoPlugins.apply(Boto::Configuration.new(env_name: "test"), @dir)

    refute config.declared?(:database)
  end
end
