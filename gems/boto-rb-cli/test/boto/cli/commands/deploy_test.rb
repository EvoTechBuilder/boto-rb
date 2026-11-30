# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::DeployCommandTest < Minitest::Test
  BOTOFILE = <<~BOTOFILE
    solution "loja"
    project "dominio", template: :library
    project "pedidos", template: :webapi, refs: %w[dominio]
    project "clientes", template: :webapi
  BOTOFILE
  PREPARE_OUTPUT = <<~TEXT
    Preparing pedidos in %<out>s
      projects  pedidos, dominio
      skipped   clientes
    Ready: run `boto deploy` in %<out>s
  TEXT
  BUNDLE_CONFIG = <<~YAML
    ---
    BUNDLE_DEPLOYMENT: "true"
    BUNDLE_WITHOUT: "development:test:boto_project_clientes"
  YAML
  SUCCEEDING_RUNNER = ->(_command, chdir:, env:) { true }
  FAILING_RUNNER = ->(_command, chdir:, env:) { false }

  def test_prepare_copies_installs_and_reports
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      calls = []
      runner = lambda do |command, chdir:, env:|
        calls << [command, chdir, env]
        true
      end
      out_io = StringIO.new

      assert_equal 0, deploy(["prepare", "pedidos", "--out", out], root, out: out_io, runner: runner).call
      assert_equal format(PREPARE_OUTPUT, out: out), out_io.string
      assert_equal BUNDLE_CONFIG, File.read(File.join(out, ".bundle/config"))
      assert_equal [[%w[bundle install], out, { "BUNDLE_GEMFILE" => File.join(out, "Gemfile") }]], calls
      assert_path_exists File.join(out, "apps/pedidos/endpoints/order.rb")
      refute_path_exists File.join(out, "apps/clientes")
    end
  end

  def test_prepare_without_out_raises_usage
    Dir.mktmpdir do |base|
      root, = paths(base)
      write_solution(root)

      assert_usage_error(["prepare", "pedidos"], root)
    end
  end

  def test_prepare_without_project_raises_usage
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      assert_usage_error(["prepare", "--out", out], root)
    end
  end

  def test_unknown_project_raises
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      error = assert_raises(Boto::CLI::Error) { deploy(["prepare", "ghost", "--out", out], root).call }
      assert_equal %(unknown project "ghost"), error.message
    end
  end

  def test_library_project_raises
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      error = assert_raises(Boto::CLI::Error) { deploy(["prepare", "dominio", "--out", out], root).call }
      assert_equal %(project "dominio" (library) cannot be deployed: only HTTP projects run as a service),
                   error.message
    end
  end

  def test_out_inside_the_solution_raises
    Dir.mktmpdir do |base|
      root, = paths(base)
      write_solution(root)
      out = File.join(root, "deploy")

      error = assert_raises(Boto::CLI::Error) { deploy(["prepare", "pedidos", "--out", out], root).call }
      assert_equal "--out must be outside the solution", error.message
    end
  end

  def test_out_not_empty_raises
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      FileUtils.mkdir_p(out)
      File.write(File.join(out, "old.txt"), "x")

      error = assert_raises(Boto::CLI::Error) { deploy(["prepare", "pedidos", "--out", out], root).call }
      assert_equal "--out DIR is not empty", error.message
    end
  end

  def test_failed_install_returns_failure
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      err = StringIO.new

      status = deploy(["prepare", "pedidos", "--out", out], root, err: err, runner: FAILING_RUNNER).call
      assert_equal 1, status
      assert_equal "bundle install failed in #{out}\n", err.string
    end
  end

  def test_deploy_without_subcommand_raises_usage
    Dir.mktmpdir do |base|
      root, = paths(base)
      write_solution(root)

      assert_usage_error([], root)
      assert_usage_error(["pedidos"], root)
    end
  end

  private

  def paths(base)
    [File.join(base, "loja"), File.join(base, "deploy")]
  end

  def write_solution(root)
    write(root, "Botofile", BOTOFILE)
    write(root, "libs/dominio/endpoints/customer.rb", "class Dominio::Customer; end\n")
    write(root, "apps/pedidos/endpoints/order.rb", "class Pedidos::Order; end\n")
    write(root, "apps/clientes/endpoints/client.rb", "class Clientes::Client; end\n")
    %w[Gemfile Gemfile.projects Gemfile.lock .ruby-version].each { write(root, _1, "x") }
  end

  def write(root, relative_path, content)
    path = File.join(root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def deploy(argv, root, out: StringIO.new, err: StringIO.new, runner: SUCCEEDING_RUNNER)
    Boto::CLI::Commands::Deploy.new(argv, out: out, err: err, cwd: root, process_runner: runner)
  end

  def assert_usage_error(argv, root)
    error = assert_raises(Boto::CLI::Error) { deploy(argv, root).call }
    assert_equal Boto::CLI::Commands::Deploy::USAGE, error.message
  end
end
