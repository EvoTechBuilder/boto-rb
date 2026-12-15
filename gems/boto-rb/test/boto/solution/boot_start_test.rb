# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

class Boto::BootStartTest < Minitest::Test
  FIXTURE = File.expand_path("../../fixtures/environment", __dir__)
  STARTER = "Boto::BootStartTest::Starter"
  STARTER_PLUGINS_FILE = "Boto::Plugin.configure { |plugin| plugin.use #{STARTER} }"
  ENV_NAME = "test"

  # Counts the start calls it receives, so a test can tell whether the app started it.
  class Starter < Boto::Plugin
    attr_reader :starts

    def configure(**) = @starts = 0

    def start = @starts += 1
  end

  def setup
    @root = Dir.mktmpdir("boto-start")
    FileUtils.cp_r(File.join(FIXTURE, "."), @root)
    write("apps/orders/config/plugins.rb", STARTER_PLUGINS_FILE)
    @boots = []
  end

  def teardown
    @boots.each(&:shutdown)
    FileUtils.remove_entry(@root)
  end

  def test_app_with_start_false_does_not_start_plugins
    starter = starter_of(build_boot.app("orders", start: false, env_name: ENV_NAME))

    assert_equal 0, starter.starts
  end

  def test_app_starts_plugins_by_default
    starter = starter_of(build_boot.app("orders", env_name: ENV_NAME))

    assert_equal 1, starter.starts
  end

  def test_app_with_start_true_starts_plugins_once
    starter = starter_of(build_boot.app("orders", start: true, env_name: ENV_NAME))

    assert_equal 1, starter.starts
  end

  def test_start_false_returns_the_started_app_already_cached
    boot = build_boot
    started = boot.app("orders", env_name: ENV_NAME)

    assert_same started, boot.app("orders", start: false, env_name: ENV_NAME)
  end

  def test_start_true_after_a_stopped_app_builds_a_started_one
    boot = build_boot
    stopped = boot.app("orders", start: false, env_name: ENV_NAME)
    started = boot.app("orders", start: true, env_name: ENV_NAME)

    refute_same stopped, started
    assert_equal 1, starter_of(started).starts
  end

  def test_shutdown_with_a_stopped_app_does_not_raise
    boot = build_boot
    boot.app("orders", start: false, env_name: ENV_NAME)

    boot.shutdown
  end

  private

  def starter_of(app) = app.plugins.find { it.is_a?(Starter) }

  def build_boot
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(@root, "Botofile")), root: @root,
                                                                             env: {}, warn_output: StringIO.new)
    @boots << boot
    boot
  end

  def write(relative_path, content)
    path = File.join(@root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
