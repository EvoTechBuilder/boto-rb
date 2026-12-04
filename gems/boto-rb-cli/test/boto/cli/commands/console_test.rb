# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::ConsoleCommandTest < Minitest::Test
  SOLUTION_NAME = "loja"
  LIBRARY = "dominio"
  ORDERS = "pedidos"
  CUSTOMERS = "clientes"
  # Projects that become top-level namespaces; the console must show only the loaded ones.
  NAMESPACES = %w[Clientes Dominio Pedidos].freeze
  MARKER = "Marker"

  def setup
    @root = Dir.mktmpdir
    @dir = create_solution(@root)
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_without_project_loads_every_project
    status, seen = run_console

    assert_equal 0, status
    assert_equal NAMESPACES, seen
  end

  def test_project_loads_only_itself_and_its_references
    _status, seen = run_console([ORDERS])

    assert_equal %w[Dominio Pedidos], seen
  end

  def test_boto_project_is_the_default_project
    _status, seen = run_console([], env: { "BOTO_PROJECT" => ORDERS })

    assert_equal %w[Dominio Pedidos], seen
  end

  def test_project_argument_wins_over_boto_project
    _status, seen = run_console([CUSTOMERS], env: { "BOTO_PROJECT" => ORDERS })

    assert_equal %w[Clientes], seen
  end

  def test_unknown_project_raises
    error = assert_raises(Boto::CLI::Error) { run_console(["ghost"]) }
    assert_equal %(unknown project "ghost"), error.message
  end

  def test_unknown_boto_project_raises
    error = assert_raises(Boto::CLI::Error) { run_console([], env: { "BOTO_PROJECT" => "ghost" }) }
    assert_equal %(unknown project "ghost" (from BOTO_PROJECT)), error.message
  end

  def test_more_than_one_project_raises_usage
    error = assert_raises(Boto::CLI::Error) { run_console([ORDERS, LIBRARY]) }
    assert_equal "Usage: boto console [project]", error.message
  end

  def test_prints_the_environment_and_the_loaded_projects
    out = StringIO.new

    run_console([ORDERS], out: out, env: { "BOTO_ENV" => "test" })

    assert_equal "Boto console (test): dominio, pedidos\n", out.string
  end

  def test_shuts_down_after_the_session
    run_console([ORDERS])

    assert_empty visible_namespaces
  end

  def test_shuts_down_when_the_session_raises
    assert_raises(RuntimeError) { run_console(repl: -> { raise "session failed" }) }

    assert_empty visible_namespaces
  end

  private

  def create_solution(root)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::New.new([SOLUTION_NAME], cwd: root, **quiet).call
    dir = File.join(root, SOLUTION_NAME)
    Boto::CLI::Commands::Add.new(["library", LIBRARY], cwd: dir, **quiet).call
    Boto::CLI::Commands::Add.new(["webapi", ORDERS, "--refs", LIBRARY], cwd: dir, **quiet).call
    Boto::CLI::Commands::Add.new(["webapi", CUSTOMERS], cwd: dir, **quiet).call
    [LIBRARY, ORDERS, CUSTOMERS].each { |name| add_marker(dir, name) }
    dir
  end

  # Returns the exit status and the namespaces the REPL could see.
  def run_console(argv = [], env: {}, out: StringIO.new, repl: nil)
    seen = []
    repl ||= -> { seen.concat(visible_namespaces) }
    command = Boto::CLI::Commands::Console.new(argv, out: out, err: StringIO.new, cwd: @dir, env: env,
                                                     repl: repl)
    [command.call, seen]
  end

  # The loader leaves the empty namespace module behind after unload, so a namespace counts only with its marker.
  def visible_namespaces
    NAMESPACES.select { |name| Object.const_defined?(name) && Object.const_get(name).const_defined?(MARKER, false) }
  end

  # Gives each project one constant under its namespace, so the console has code to show.
  def add_marker(dir, name)
    project_dir = Dir.glob(File.join(dir, "{apps,libs}", name)).first
    FileUtils.mkdir_p(File.join(project_dir, "src", "operations"))
    File.write(File.join(project_dir, "src", "operations", "marker.rb"),
               "module #{name.capitalize}\n  class #{MARKER}; end\nend\n")
  end
end
