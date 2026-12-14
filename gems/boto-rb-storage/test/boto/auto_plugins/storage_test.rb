# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class StorageAutoPluginTest < Minitest::Test
  # The part of Boto::Configuration that AutoPlugins.apply reads and writes.
  class FakeConfig
    attr_reader :declared

    def initialize = @declared = []
    def declared?(name) = @declared.include?(name)
    def declare_plugin(name) = @declared << name
  end

  def setup = @dir = Dir.mktmpdir("storage-auto")

  def teardown = FileUtils.remove_entry(@dir)

  def test_a_project_with_storage_yml_gets_the_storage_plugin
    write("config/storage.yml", "local:\n  service: Disk\n  root: tmp/local\n")
    config = FakeConfig.new

    Boto::AutoPlugins.apply(config, @dir)

    assert_includes config.declared, :storage
  end

  def test_a_project_without_storage_yml_gets_no_storage_plugin
    config = FakeConfig.new

    Boto::AutoPlugins.apply(config, @dir)

    refute_includes config.declared, :storage
  end

  def test_the_core_resolves_the_name_to_the_storage_plugin
    assert_equal Boto::Plugins::Storage, Boto::Configuration::PluginLookup.resolve(:storage)
  end

  private

  def write(relative, text)
    path = File.join(@dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, text)
  end
end
