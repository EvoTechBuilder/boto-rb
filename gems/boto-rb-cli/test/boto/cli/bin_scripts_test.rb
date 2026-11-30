# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "open3"
require "rbconfig"
require "stringio"
require "tmpdir"

class Boto::CLI::BinScriptsTest < Minitest::Test
  PROJECT_LOCALS = { name: "pedidos", gems: [] }.freeze

  def test_solution_scripts_have_valid_syntax
    with_solution do |solution|
      scripts = Dir.glob(File.join(solution, "bin", "*"))

      assert_equal 4, scripts.size
      scripts.each { |script| assert_valid_syntax(script) }
    end
  end

  def test_project_scripts_have_valid_syntax
    Dir.mktmpdir do |project|
      Boto::CLI::Generator.new(Boto::CLI::Generator.official_dir("project")).generate(project, PROJECT_LOCALS)

      scripts = Dir.glob(File.join(project, "bin", "*"))

      assert_equal 2, scripts.size
      scripts.each { |script| assert_valid_syntax(script) }
    end
  end

  def test_setup_copies_missing_env_files_and_never_overwrites
    with_solution do |solution|
      write(solution, "apps/api/.env.example", "A=1\n")
      write(solution, "apps/web/.env.example", "B=2\n")
      write(solution, "apps/web/.env", "B=keep\n")

      out, status = run_setup(solution)

      assert status.success?, out
      assert_equal "A=1\n", File.read(File.join(solution, "apps/api/.env"))
      assert_equal "B=keep\n", File.read(File.join(solution, "apps/web/.env"))
      assert_includes out, "create apps/api/.env (fill in its values)"
      refute_includes out, "apps/web/.env (fill"
      assert_includes out, "Done. Run bin/dev to start the solution."
    end
  end

  def test_setup_is_idempotent
    with_solution do |solution|
      write(solution, "libs/core/.env.example", "C=3\n")
      run_setup(solution)
      out, status = run_setup(solution)

      assert status.success?, out
      refute_includes out, "create "
      assert_equal "C=3\n", File.read(File.join(solution, "libs/core/.env"))
    end
  end

  private

  def with_solution
    Dir.mktmpdir do |cwd|
      Boto::CLI::Commands::New.new(["shop"], out: StringIO.new, err: StringIO.new, cwd: cwd).call
      yield File.join(cwd, "shop")
    end
  end

  def assert_valid_syntax(script)
    out, status = Open3.capture2e(RbConfig.ruby, "-c", script)

    assert status.success?, "#{script}: #{out}"
  end

  # A fake bundle that always succeeds, so bin/setup never touches the network.
  def run_setup(solution)
    Dir.mktmpdir do |stubs|
      bundle = File.join(stubs, "bundle")
      File.write(bundle, "#!/bin/sh\nexit 0\n")
      File.chmod(0o755, bundle)
      env = { "PATH" => "#{stubs}#{File::PATH_SEPARATOR}#{ENV.fetch("PATH")}" }
      out, status = Open3.capture2e(env, RbConfig.ruby, File.join(solution, "bin", "setup"))
      [out, status]
    end
  end

  def write(root, relative, content)
    path = File.join(root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
