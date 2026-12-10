# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

# config/plugins.rb may name a class of the project (an auth strategy, a rate limit key): Boot#configuration, the
# path of boto db, boto check and boto run, reads it without eager loading the project.
class Boto::BootConfigurationConstantsTest < Minitest::Test
  FIXTURE = File.expand_path("../../fixtures/environment", __dir__)
  ENV_NAME = "test"
  PLUGIN_FILE = <<~RUBY
    # frozen_string_literal: true

    class Orders::Marker < Boto::Plugin
      def configure(**) = nil
    end
  RUBY
  PLUGINS_FILE = "Boto::Plugin.configure { |plugin| plugin.use Orders::Marker }"

  def setup
    @root = Dir.mktmpdir("boto-config-constants")
    FileUtils.cp_r(File.join(FIXTURE, "."), @root)
    write("apps/orders/operations/marker.rb", PLUGIN_FILE)
    write("apps/orders/config/plugins.rb", PLUGINS_FILE)
    @boots = []
  end

  def teardown
    @boots.each(&:shutdown)
    FileUtils.remove_entry(@root)
  end

  def test_configuration_resolves_a_class_of_the_project
    config = build_boot.configuration("orders", env_name: ENV_NAME)

    assert_includes config.plugin_classes.map(&:name), "Orders::Marker"
  end

  def test_configuration_leaves_no_loader_behind
    build_boot.configuration("orders", env_name: ENV_NAME)

    refute Object.const_defined?(:Orders, false) && Orders.const_defined?(:Marker, false)
  end

  def test_another_boot_builds_the_app_after_a_configuration
    build_boot.configuration("orders", env_name: ENV_NAME)

    app = build_boot.app("orders", env_name: ENV_NAME)

    assert(app.plugins.any? { _1.class.name == "Orders::Marker" })
  end

  # boto run keeps the server's boot alive and reads configurations through another one.
  def test_configuration_reads_through_the_loader_of_another_live_boot
    build_boot.app("orders", env_name: ENV_NAME)

    config = build_boot.configuration("orders", env_name: ENV_NAME)

    assert_includes config.plugin_classes.map(&:name), "Orders::Marker"
  end

  private

  def build_boot
    solution = Boto::Botofile.load(File.join(@root, "Botofile"))
    Boto::Boot.new(solution, root: @root, env: {}, warn_output: StringIO.new).tap { @boots << _1 }
  end

  def write(path, content)
    full = File.join(@root, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, content)
  end
end
