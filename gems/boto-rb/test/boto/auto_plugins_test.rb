# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::AutoPluginsTest < Minitest::Test
  REGISTRATION = <<~RUBY
    Boto::AutoPlugins.register(:health) { |dir| File.file?(File.join(dir, "marker")) }
  RUBY

  def setup
    @gem_root = File.realpath(Dir.mktmpdir("fake-auto-plugin-gem"))
    @project_dir = File.realpath(Dir.mktmpdir("auto-plugin-project"))
    $LOAD_PATH.unshift(@gem_root)
    Boto::AutoPlugins.reset!
  end

  def teardown
    $LOAD_PATH.delete(@gem_root)
    Boto::AutoPlugins.reset!
    FileUtils.remove_entry(@gem_root)
    FileUtils.remove_entry(@project_dir)
  end

  def write_registration(source = REGISTRATION)
    dir = File.join(@gem_root, "boto", "auto_plugins")
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "demo.rb"), source)
  end

  def configuration = Boto::Configuration.new(env_name: "test", project_dir: @project_dir)

  def test_a_gem_registration_turns_the_plugin_on_when_its_condition_holds
    write_registration
    File.write(File.join(@project_dir, "marker"), "")

    assert Boto::AutoPlugins.apply(configuration, @project_dir).declared?(:health)
  end

  def test_the_plugin_stays_off_when_its_condition_does_not_hold
    write_registration

    refute Boto::AutoPlugins.apply(configuration, @project_dir).declared?(:health)
  end

  def test_a_plugin_the_project_declares_is_not_added_twice
    write_registration
    File.write(File.join(@project_dir, "marker"), "")
    config = configuration.declare_plugin(:health)

    Boto::AutoPlugins.apply(config, @project_dir)

    assert_equal 1, config.plugins.count { _1.class.plugin_name == :health }
  end

  def test_the_project_dir_reaches_the_plugins
    config = configuration.declare_plugin(:health)

    assert_equal @project_dir, config.plugin(:health).project_dir
  end

  def test_register_outside_a_registration_file_is_an_error
    assert_raises(ArgumentError) { Boto::AutoPlugins.register(:health) { true } }
  end

  def test_reset_runs_the_registrations_again
    write_registration
    File.write(File.join(@project_dir, "marker"), "")
    Boto::AutoPlugins.apply(configuration, @project_dir)

    Boto::AutoPlugins.reset!

    assert Boto::AutoPlugins.apply(configuration, @project_dir).declared?(:health)
  end
end
