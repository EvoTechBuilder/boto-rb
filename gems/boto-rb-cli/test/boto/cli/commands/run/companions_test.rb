# frozen_string_literal: true

require "test_helper"
require "support/inline_worker_pool"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunCompanionsTest < Minitest::Test
  include RunCommandHelpers

  RACK_APP = ->(_env) { [200, {}, []] }
  PRODUCTION_ENV = { "BOTO_ENV" => "production", "API_TOKENS" => "t",
                     "DATABASE_URL" => "sqlite://db/production.sqlite3" }.freeze

  # A companion app that records its lifecycle in the events list, as a Boto::App-like object does.
  class CompanionLifecycle
    def initialize(events) = @events = events
    def call(_env) = [200, {}, []]
    def start = @events << :start
    def stop = @events << :stop
  end

  def setup
    Boto::CLI::Companion.reset!
    @recorded = []
    recorded = @recorded
    Boto::CLI::Companion.define(:management_ui) do |companion|
      companion.port env: "BOTO_MANAGEMENT_PORT", default: 3900
      companion.app do |context|
        recorded << context
        RACK_APP
      end
    end
  end

  def define_companion(app)
    Boto::CLI::Companion.reset!
    Boto::CLI::Companion.define(:management_ui) do |companion|
      companion.port env: "BOTO_MANAGEMENT_PORT", default: 3900
      companion.app { app }
    end
  end

  def teardown
    Boto::CLI::Companion.reset!
  end

  def test_serves_the_companion_beside_the_solution_on_its_default_port
    out = StringIO.new

    assert_equal 0, run_command([], out: out)

    assert_equal [3000, 3001, 3900], @server.apps_by_port.keys.sort
    assert_same RACK_APP, @server.apps_by_port.fetch(3900)
    assert_includes out.string, "  management-ui  http://127.0.0.1:3900\n"
  end

  def test_the_port_variable_fixes_the_companion_port
    run_command([], env: { "BOTO_MANAGEMENT_PORT" => "4900" })

    assert_includes @server.apps_by_port.keys, 4900
    refute_includes @server.apps_by_port.keys, 3900
  end

  def test_port_zero_takes_a_free_port
    free_port = ->(host) { host == HOST ? 4555 : raise("wrong host") }

    run_command([], env: { "BOTO_MANAGEMENT_PORT" => "0" }, free_port: free_port)

    assert_includes @server.apps_by_port.keys, 4555
  end

  def test_the_context_has_the_apps_ports_gateways_and_environment
    run_command([])

    context = @recorded.first
    assert_equal [WEBAPI, BILLING], context.apps.keys.sort
    assert_same @server.apps_by_port.fetch(3000), context.apps.fetch(WEBAPI)
    assert_equal({ WEBAPI => 3000, BILLING => 3001 }, context.ports.slice(WEBAPI, BILLING))
    assert_equal({}, context.gateways)
    assert_equal "development", context.env_name
    assert_equal HOST, context.host
    assert_includes context.solution.projects.map(&:name), LIBRARY
  end

  def test_the_context_has_the_plugins_of_a_spa_served_by_vite
    with_frontend_solution(plugins: true) do |dir|
      run_with_fakes(["--no-reload"], cwd: dir)

      plugins = @recorded.first.frontends.fetch(PAINEL).plugins
      assert_includes plugins.map { it.class.plugin_name }, :health
    end
  end

  def test_a_spa_without_plugins_file_is_not_in_the_context
    with_frontend_solution do |dir|
      run_with_fakes(["--no-reload"], cwd: dir)

      assert_empty @recorded.first.frontends
    end
  end

  def test_the_projects_env_gets_the_management_url_of_the_companion
    run_command([], env: { "BOTO_MANAGEMENT_PORT" => "4900" })

    assert_equal "http://127.0.0.1:4900", @server.apps_by_port.fetch(3000).env["BOTO_MANAGEMENT_URL"]
  end

  def test_the_projects_env_has_no_management_url_without_the_companion
    run_command([WEBAPI])

    assert_nil @server.apps_by_port.fetch(3000).env["BOTO_MANAGEMENT_URL"]
  end

  def test_an_explicit_project_serves_no_companion
    run_command([WEBAPI])

    assert_equal [3000], @server.apps_by_port.keys
    assert_empty @recorded
  end

  def test_the_project_variable_serves_no_companion
    run_command([], env: { "BOTO_PROJECT" => WEBAPI })

    assert_equal [3000], @server.apps_by_port.keys
    assert_empty @recorded
  end

  def test_the_companion_app_starts_before_the_server_and_stops_after_it
    events = []
    define_companion(CompanionLifecycle.new(events))
    server_class = Class.new(RunCommandFakes::FakeServer) { define_method(:run) { events << :run } }

    run_command([], server_class: server_class)

    assert_equal %i[start run stop], events
  end

  def test_production_serves_no_companion
    run_command([], env: PRODUCTION_ENV)

    assert_equal [3000, 3001], @server.apps_by_port.keys.sort
    assert_empty @recorded
  end

  def test_several_processes_serve_no_companion
    pools = []

    run_command(%w[--no-reload --processes 2], worker_pool_factory: InlineWorkerPool.factory(pools))

    assert_equal [3000, 3001], @server.apps_by_port.keys.sort
    assert_empty @recorded
  end
end
