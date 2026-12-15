# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"
require "rack/mock"

class Boto::BootConfigurationTest < Minitest::Test
  FIXTURE = File.expand_path("../../fixtures/environment", __dir__)
  RECORDER = "Boto::BootConfigurationTest::Recorder"
  RECORDER_OTHER = "Boto::BootConfigurationTest::Other"
  BASE_PLUGINS_FILE = "Boto::Plugin.configure { |plugin| plugin.use #{RECORDER}, label: \"base\" }"
  ENVIRONMENT_FILE_REMOVED = "project \"orders\": config/environments/development.rb was removed in 1.0"

  class Other < Boto::Plugin; end

  # Records the lifecycle calls it receives, so a test can tell whether the configuration started it.
  class Recorder < Boto::Plugin
    attr_reader :label, :limit, :events

    def configure(label:, limit: 1)
      @label = label
      @limit = limit
      @events = []
    end

    def start = @events << :start

    def stop = @events << :stop
  end

  def setup
    @root = Dir.mktmpdir("boto-configuration")
    FileUtils.cp_r(File.join(FIXTURE, "."), @root)
    @boots = []
  end

  def teardown
    @boots.each(&:shutdown)
    FileUtils.remove_entry(@root)
  end

  def test_configuration_merges_app_and_environment_plugins
    write("apps/orders/config/plugins.rb",
          "Boto::Plugin.configure { |plugin| plugin.use #{RECORDER}, label: \"base\", limit: 5 }")
    write("apps/orders/config/environments/development/plugins.rb",
          "Boto::Plugin.configure { |plugin| plugin.use #{RECORDER}, label: \"dev\" }")

    plugin = recorder(build_boot.configuration("orders", env_name: "development"))

    assert_equal ["dev", 5], [plugin.label, plugin.limit]
  end

  def test_environment_redeclaration_merges_options_and_keeps_the_position
    write("apps/orders/config/plugins.rb", <<~RUBY)
      Boto::Plugin.configure do |plugin|
        plugin.use #{RECORDER}, label: "base"
        plugin.use #{RECORDER_OTHER}
      end
    RUBY
    write("apps/orders/config/environments/development/plugins.rb",
          "Boto::Plugin.configure { |plugin| plugin.use #{RECORDER}, limit: 9 }")

    config = build_boot.configuration("orders", env_name: "development")

    assert_equal [Recorder, Other], config.plugins.map(&:class)
    assert_equal ["base", 9], [recorder(config).label, recorder(config).limit]
  end

  def test_configuration_applies_the_project_env_file
    write("apps/orders/.env", "ORDERS_GREETING=oi\n")

    config = build_boot.configuration("orders", env_name: "development")

    assert_equal "development", config.env_name
    assert_equal "oi", config.env["ORDERS_GREETING"]
  end

  def test_configuration_does_not_start_plugins_or_check_isolation
    write("apps/orders/config/plugins.rb", BASE_PLUGINS_FILE)
    boot = build_boot

    plugin = recorder(boot.configuration("orders", env_name: "production"))

    assert_empty plugin.events
    assert_empty boot.checked_projects
  end

  def test_plugins_file_and_environment_plugins_file_are_applied_in_order
    write("apps/orders/config/plugins.rb", BASE_PLUGINS_FILE)
    write("apps/orders/config/environments/development/plugins.rb",
          "Boto::Plugin.configure { |plugin| plugin.use #{RECORDER}, label: \"dev\" }")

    plugin = recorder(build_boot.configuration("orders", env_name: "development"))

    assert_equal "dev", plugin.label
  end

  def test_app_use_in_config_app_stops_the_boot
    write("apps/orders/config/app.rb", "Boto.configure { |app| app.use #{RECORDER}, label: \"base\" }")
    output = StringIO.new

    error = assert_raises(Boto::Configuration::RemovedError) do
      build_boot(warn_output: output).configuration("orders", env_name: "development")
    end

    assert_includes error.message, "app.use was removed in 1.0 (#{@root}/apps/orders/config/app.rb:1)"
    assert_includes error.message, "config/plugins.rb"
    assert_empty output.string
  end

  def test_environment_file_stops_the_boot_and_names_the_new_paths
    write("apps/orders/config/plugins.rb", BASE_PLUGINS_FILE)
    write("apps/orders/config/environments/development.rb", "Boto.configure { |_app| }")

    error = assert_raises(Boto::Configuration::RemovedError) do
      build_boot.configuration("orders", env_name: "development")
    end

    assert_equal ENVIRONMENT_FILE_REMOVED, error.message.lines.first.chomp
    assert_includes error.message, "config/environments/development/app.rb"
    assert_includes error.message, "config/environments/development/plugins.rb"
  end

  def test_environment_file_is_refused_only_for_its_environment
    write("apps/orders/config/plugins.rb", BASE_PLUGINS_FILE)
    write("apps/orders/config/environments/development.rb", "Boto.configure { |_app| }")

    config = build_boot.configuration("orders", env_name: "production")

    assert_equal "production", config.env_name
  end

  def test_plugins_file_does_not_warn
    write("apps/orders/config/plugins.rb", BASE_PLUGINS_FILE)
    output = StringIO.new

    build_boot(warn_output: output).configuration("orders", env_name: "development")

    assert_empty output.string
  end

  def test_app_runs_the_middlewares_of_config_app_and_the_middlewares_folder
    write("apps/orders/middlewares/stamp.rb", <<~RUBY)
      class Orders::Middlewares::Stamp < Boto::Middleware
        def call(env)
          status, headers, body = call_next(env)
          [status, headers.merge("x-stamp" => "1"), body]
        end
      end
    RUBY
    write("apps/orders/config/app.rb", "Boto.configure { |app| app.middleware [Orders::Middlewares::Stamp] }")

    response = Rack::MockRequest.new(build_boot.app("orders", env_name: "test")).get("/missing")

    assert_equal [404, "1"], [response.status, response.headers["x-stamp"]]
  end

  # The usual pre-0.29 project: config/app.rb names the middleware before the eager load reaches it.
  def test_app_explains_a_middleware_still_named_after_the_old_namespace
    write("apps/orders/middlewares/stamp.rb", "class Orders::Stamp < Boto::Middleware\nend\n")

    error = assert_raises(Boto::App::BootError) { build_boot.app("orders", env_name: "test") }

    assert_includes error.message, "middlewares/stamp.rb must define Orders::Middlewares::Stamp"
  ensure
    Orders.send(:remove_const, :Stamp) if defined?(Orders) && Orders.const_defined?(:Stamp, false)
  end

  def test_configuration_refuses_an_invalid_environment_name
    error = assert_raises(Boto::Boot::InvalidEnvironmentError) do
      build_boot.configuration("orders", env_name: "Prod")
    end

    assert_includes error.message, '"Prod"'
  end

  private

  def recorder(config) = config.plugin(:recorder)

  def build_boot(env: {}, warn_output: StringIO.new)
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(@root, "Botofile")), root: @root,
                                                                             env: env, warn_output: warn_output)
    @boots << boot
    boot
  end

  def write(relative_path, content)
    path = File.join(@root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
