# frozen_string_literal: true

require "test_helper"
require "support/inline_worker_pool"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunFrontendTest < Minitest::Test
  include RunCommandHelpers

  def test_development_reload_rewrites_the_client_of_a_frontend
    events = []
    with_frontend_solution do |dir|
      env_file = File.join(dir, "apps", PEDIDOS, ".env")
      script = lambda do |apps_by_port|
        touch_future(env_file)
        Rack::MockRequest.new(apps_by_port.fetch(4101)).get("/")
      end
      factory = ->(apps_by_port, host:, **) { ScriptedServer.new(apps_by_port, host: host, script: script) }

      Boto::CLI::Commands::Run.new([PAINEL], out: StringIO.new, err: StringIO.new, cwd: dir, server_factory: factory,
                                             env: {}, client_sync_factory: ->(**) { FakeClientSync.new(events) },
                                             vite_factory: ->(**options) { FakeVite.new(events, options) }).call
    end

    assert_equal [[:client, PAINEL], [:spawn, PAINEL], [:client, PAINEL], [:stop, PAINEL]], events
  end

  def test_gateway_runs_its_spa_with_the_base_path_hmr_port_and_proxy
    with_frontend_solution(gateway: true) do |dir|
      assert_equal 0, run_with_fakes([GATEWAY, "--no-reload"], cwd: dir, free_port: free_ports(6001))

      assert_equal 1, @vites.size
      vite = @vites.first
      assert_equal File.join(dir, "apps", PAINEL), vite.options[:dir]
      assert_equal 6001, vite.options[:port]
      assert_equal({ "BOTO_BASE_PATH" => "/painel/", "BOTO_HMR_PORT" => "6001",
                     "BOTO_PROXY" => %({"/pedidos":"http://127.0.0.1:4101"}) }, vite.options[:env])
      assert_equal [3000, 4101], @server.apps_by_port.keys.sort
    end
  end

  def test_named_frontend_runs_its_apis_and_serves_at_the_root
    with_frontend_solution do |dir|
      assert_equal 0, run_with_fakes([PAINEL, "--no-reload"], cwd: dir)

      assert_equal [4101], @server.apps_by_port.keys
      assert_equal 1, @vites.size
      assert_equal({ "BOTO_BASE_PATH" => "/", "BOTO_PROXY" => %({"/pedidos":"http://127.0.0.1:4101"}) },
                   @vites.first.options[:env])
    end
  end

  def test_frontend_client_is_written_before_vite_starts_and_stops_on_shutdown
    with_frontend_solution do |dir|
      run_with_fakes([PAINEL, "--no-reload"], cwd: dir)

      assert_equal [[:client, PAINEL], [:spawn, PAINEL], [:stop, PAINEL]], @events
    end
  end

  def test_frontend_that_fails_to_start_warns_and_the_apis_keep_running
    with_frontend_solution do |dir|
      err = StringIO.new
      start_error = Boto::CLI::Error.new("npm was not found")

      assert_equal 0, run_with_fakes([PAINEL, "--no-reload"], cwd: dir, err: err, start_error: start_error)

      assert_includes err.string, "boto run: painel did not start (npm was not found)"
      assert_equal [4101], @server.apps_by_port.keys
    end
  end

  def test_frontend_client_that_fails_to_generate_warns_and_vite_still_starts
    with_frontend_solution do |dir|
      err = StringIO.new

      run_with_fakes([PAINEL, "--no-reload"], cwd: dir, err: err, client_error: RuntimeError.new("boom"))

      assert_includes err.string, "client of painel was not generated (boom)"
      assert_equal 1, @vites.size
    end
  end

  def test_frontends_do_not_start_outside_development
    with_frontend_solution do |dir|
      err = StringIO.new
      production = { "BOTO_ENV" => "production", "API_TOKENS" => "t",
                     "DATABASE_URL" => "sqlite://db/production.sqlite3" }

      run_with_fakes([PAINEL, "--no-reload"], cwd: dir, err: err, env: production)

      assert_empty @vites
      assert_empty @events
      assert_includes err.string, "painel not started: frontends need development and a single process"
    end
  end

  def test_frontends_do_not_start_with_several_processes
    with_frontend_solution do |dir|
      err = StringIO.new
      pools = []

      run_with_fakes([PAINEL, "--no-reload", "--processes", "2"], cwd: dir, err: err,
                                                                  worker_pool_factory: InlineWorkerPool.factory(pools))

      assert_empty @vites
      assert_includes err.string, "painel not started: frontends need development and a single process"
    end
  end

  def test_frontend_with_plugins_runs_as_an_app_outside_development
    with_frontend_solution(plugins: true) do |dir|
      write_port(dir, PAINEL, 4201)
      err = StringIO.new
      production = { "BOTO_ENV" => "production", "API_TOKENS" => "t",
                     "DATABASE_URL" => "sqlite://db/production.sqlite3" }

      assert_equal 0, run_with_fakes([PAINEL, "--no-reload"], cwd: dir, err: err, env: production)

      assert_empty @vites
      assert_equal [4201], @server.apps_by_port.keys
      assert_equal "<html>painel</html>", Rack::MockRequest.new(@server.apps_by_port.fetch(4201)).get("/").body
      refute_includes err.string, "frontends need development"
    end
  end

  def test_frontend_with_plugins_stays_on_vite_in_development
    with_frontend_solution(plugins: true) do |dir|
      assert_equal 0, run_with_fakes([PAINEL, "--no-reload"], cwd: dir)

      assert_equal [4101], @server.apps_by_port.keys
      assert_equal 1, @vites.size
    end
  end

  def test_frontend_runs_with_the_reloader_in_development
    with_frontend_solution(gateway: true) do |dir|
      assert_equal 0, run_with_fakes([GATEWAY], cwd: dir, free_port: free_ports(6001))

      assert_equal [3000, 4101], @server.apps_by_port.keys.sort
      assert_equal 1, @vites.size
    end
  end

  def test_frontend_without_refs_asks_for_an_api_or_npm_run_dev
    with_frontend_solution(refs: false) do |dir|
      error = assert_raises(Boto::CLI::Error) { run_with_fakes([PAINEL], cwd: dir) }

      assert_includes error.message, "painel has no API to serve"
      assert_includes error.message, "npm run dev"
    end
  end
end
