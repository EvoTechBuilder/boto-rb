# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class ConfigFileTest < Minitest::Test
  PATH = "config/storage.yml"
  DISK = "local:\n  service: Disk\n  root: storage\n"
  MIRROR_OF_LOCAL = "#{DISK}mirror:\n  service: Mirror\n  primary: local\n  mirrors: [ local ]\n"

  def test_parses_declared_services_into_a_frozen_hash
    config = parse(DISK)

    assert_equal({ "local" => { "service" => "Disk", "root" => "storage" } }, config)
    assert_predicate config, :frozen?
    assert_predicate config["local"], :frozen?
  end

  def test_renders_env_name_in_erb
    config = parse("local:\n  service: Disk\n  root: tmp/<%= env_name %>\n", env_name: "test")

    assert_equal "tmp/test", config.dig("local", "root")
  end

  def test_missing_variable_is_not_checked_here
    config = parse("amazon:\n  service: Disk\n  root: <%= env.fetch(\"ROOT\") %>\n")

    assert_includes config, "amazon"
  end

  def test_invalid_top_level_name_raises_with_path
    assert_config_error("Local:\n  service: Disk\n  root: x\n", PATH, "Local")
  end

  def test_missing_service_raises
    assert_config_error("local:\n  root: x\n", PATH, "local", "needs a service")
  end

  def test_unregistered_service_raises
    assert_config_error("local:\n  service: Nope\n", PATH, "local", "Nope")
  end

  def test_mirror_naming_an_undeclared_service_raises
    assert_config_error("#{DISK}mirror:\n  service: Mirror\n  primary: local\n  mirrors: [ nope ]\n",
                        "nope", "is not declared in this file")
  end

  def test_mirror_naming_another_mirror_raises
    text = "#{MIRROR_OF_LOCAL}outer:\n  service: Mirror\n  primary: mirror\n  mirrors: [ local ]\n"

    assert_config_error(text, "outer", "cannot be or contain another Mirror")
  end

  def test_mirror_naming_itself_raises
    text = "#{DISK}mirror:\n  service: Mirror\n  primary: local\n  mirrors: [ mirror ]\n"

    assert_config_error(text, "mirror", "cannot be the Mirror itself")
  end

  def test_mirror_with_a_prefix_raises
    text = "#{DISK}mirror:\n  service: Mirror\n  primary: local\n  mirrors: [ local ]\n  prefix: app\n"

    assert_config_error(text, "mirror", "takes only service, primary and mirrors", "prefix")
  end

  def test_mirror_without_mirrors_raises
    assert_config_error("#{DISK}mirror:\n  service: Mirror\n  primary: local\n",
                        "mirror", "mirrors must be a non-empty list")
  end

  def test_invalid_yaml_raises_with_path
    assert_config_error("local: [\n", PATH, "could not be parsed")
  end

  def test_invalid_erb_raises_with_path
    assert_config_error("local:\n  service: Disk\n  root: <%= 1 + %>\n", PATH, "could not be parsed")
  end

  def test_empty_file_raises
    assert_config_error("", PATH, "declares no storage service")
  end

  def test_load_reads_the_file_of_the_project
    Dir.mktmpdir do |dir|
      write_config(dir, DISK)

      assert Boto::Storage::ConfigFile.exist?(dir)
      assert_equal "storage", Boto::Storage::ConfigFile.load(project_dir: dir, env: {}).dig("local", "root")
    end
  end

  def test_exist_is_false_without_the_file
    Dir.mktmpdir { |dir| refute Boto::Storage::ConfigFile.exist?(dir) }
  end

  private

  def parse(text, env_name: "test")
    Boto::Storage::ConfigFile.parse(text, path: PATH, env: {}, env_name: env_name)
  end

  def assert_config_error(text, *fragments)
    error = assert_raises(Boto::Storage::ConfigError) { parse(text) }

    fragments.each { |fragment| assert_includes error.message, fragment }
  end

  def write_config(dir, text)
    FileUtils.mkdir_p(File.join(dir, "config"))
    File.write(File.join(dir, Boto::Storage::ConfigFile::RELATIVE_PATH), text)
  end
end
