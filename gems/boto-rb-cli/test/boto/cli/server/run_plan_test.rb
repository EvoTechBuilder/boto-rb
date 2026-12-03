# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::RunPlanTest < Minitest::Test
  HOST = "127.0.0.1"
  DEFAULT_PORT = 3000
  WEBAPI = %(project "api", template: :webapi\n)
  SPA = %(project "painel", template: :spa, refs: %w[api]\n)
  NO_FREE_PORT = ->(_host) { raise "a free port was not expected in this test" }

  def setup
    @root = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_unknown_project_raises_the_command_message
    error = assert_raises(Boto::CLI::Error) do
      run_plan.select_projects(solution(WEBAPI), options(project: "nope", project_explicit: true))
    end

    assert_equal %(unknown project "nope"), error.message
  end

  def test_unknown_project_from_boto_project_names_the_variable
    error = assert_raises(Boto::CLI::Error) do
      run_plan.select_projects(solution(WEBAPI), options(project: "nope", project_explicit: false))
    end

    assert_equal %(unknown project "nope" (from BOTO_PROJECT)), error.message
  end

  def test_a_library_named_as_project_cannot_be_served
    plan = solution(%(project "shared", template: :library\n))
    error = assert_raises(Boto::CLI::Error) { run_plan.select_projects(plan, options(project: "shared")) }

    assert_equal %(project "shared" (library) cannot be served), error.message
  end

  def test_without_a_project_libraries_are_left_out_of_the_run
    plan = solution(%(project "shared", template: :library\n) + WEBAPI)

    assert_equal %w[api], run_plan.select_projects(plan, options).map(&:name)
  end

  def test_without_a_servable_project_the_run_raises
    error = assert_raises(Boto::CLI::Error) do
      run_plan.select_projects(solution(%(project "shared", template: :library\n)), options)
    end

    assert_match(/\Ano servable projects \(/, error.message)
  end

  def test_projects_without_a_port_take_the_sequence_from_the_default
    plan = solution(WEBAPI + %(project "billing", template: :webapi\n))
    assignment = run_plan.assign_ports(plan.topological_order, options)

    assert_equal({ "api" => DEFAULT_PORT, "billing" => DEFAULT_PORT + 1 }, assignment.ports)
  end

  def test_the_port_option_is_the_first_port
    plan = solution(WEBAPI + %(project "billing", template: :webapi\n))
    assignment = run_plan.assign_ports(plan.topological_order, options(port: 4000))

    assert_equal({ "api" => 4000, "billing" => 4001 }, assignment.ports)
  end

  def test_a_lone_named_project_takes_the_process_port
    plan = solution(WEBAPI)
    runner = run_plan(env: { "PORT" => "5000" })
    assignment = runner.assign_ports(plan.topological_order, options(project: "api", project_explicit: true))

    assert_equal({ "api" => 5000 }, assignment.ports)
  end

  def test_port_zero_asks_the_free_port_picker_for_the_host
    hosts = []
    free = lambda do |host|
      hosts << host
      6001
    end
    plan = solution(WEBAPI)
    runner = run_plan(env: { "PORT" => "0" }, free_port: free)
    assignment = runner.assign_ports(plan.topological_order, options(project: "api", project_explicit: true))

    assert_equal({ "api" => 6001 }, assignment.ports)
    assert_equal [HOST], hosts
  end

  def test_frontends_are_left_out_of_the_ruby_ports_in_development
    plan = solution(WEBAPI + SPA)
    ports = { "api" => 3000, "painel" => 3001 }

    assert_equal ["painel"], run_plan.frontend_names(plan, ports)
    assert_equal({ "api" => 3000 }, run_plan.ruby_ports(plan, ports))
  end

  def test_a_spa_with_an_app_file_is_a_ruby_app_outside_development
    write(File.join("apps", "painel", "config", "plugins.rb"), "")
    ports = { "api" => 3000, "painel" => 3001 }
    runner = run_plan(development: false)

    assert_empty runner.frontend_names(solution(WEBAPI + SPA), ports)
    assert_equal ports, runner.ruby_ports(solution(WEBAPI + SPA), ports)
  end

  private

  def run_plan(env: {}, development: true, free_port: NO_FREE_PORT)
    Boto::CLI::Server::RunPlan.new(
      cwd: @root, env: env, env_name: development ? "development" : "production", development: development,
      free_port: free_port, default_port: DEFAULT_PORT
    )
  end

  def options(project: nil, project_explicit: false, port: nil)
    { project: project, project_explicit: project_explicit, port: port, host: HOST }
  end

  def solution(projects)
    Boto::Botofile.parse(%(solution "shop"\n#{projects}), path: "Botofile")
  end

  def write(relative_path, content)
    path = File.join(@root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
