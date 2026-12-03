# frozen_string_literal: true

require "test_helper"
require "support/add_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::AddErrorsTest < Minitest::Test
  include AddCommandHelpers

  def test_template_without_files_raises
    with_solution do |dir|
      error = assert_raises(Boto::CLI::Error) { add_command(%w[worker x], cwd: dir).call }
      assert_equal "template :worker has no files yet", error.message
      refute File.exist?(File.join(dir, "workers/x"))
    end
  end

  def test_unknown_ref_raises_and_writes_nothing
    with_solution do |dir|
      botofile = read(dir, "Botofile")

      error = assert_raises(Boto::CLI::Error) { add_command(%w[demo x --refs ghost], cwd: dir).call }

      assert_equal %(unknown project "ghost"), error.message
      assert_equal botofile, read(dir, "Botofile")
      refute File.exist?(File.join(dir, "apps/x"))
    end
  end

  def test_empty_ref_in_list_raises
    with_solution do |dir|
      error = assert_raises(Boto::CLI::Error) { add_command(%w[demo x --refs a,,b], cwd: dir).call }
      assert_equal %(invalid refs "a,,b"), error.message
    end
  end

  def test_invalid_botofile_line_writes_nothing
    with_solution do |dir|
      add_command(%w[library dominio], cwd: dir).call
      botofile = read(dir, "Botofile")

      assert_raises(Boto::Botofile::InvalidError) { add_command(%w[demo x --refs dominio,dominio], cwd: dir).call }

      assert_equal botofile, read(dir, "Botofile")
      refute File.exist?(File.join(dir, "apps/x"))
    end
  end

  def test_invalid_name_raises
    with_solution do |dir|
      ["Api", "1api", "../x", ""].each do |name|
        error = assert_raises(Boto::CLI::Error) { add_command(["webapi", name], cwd: dir).call }
        assert_equal %(invalid project name "#{name}"), error.message
      end
    end
  end

  def test_duplicate_project_raises
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      error = assert_raises(Boto::CLI::Error) { add_command(%w[library api], cwd: dir).call }
      assert_equal %(project "api" already exists), error.message
    end
  end

  def test_existing_target_directory_raises
    with_solution do |dir|
      FileUtils.mkdir_p(File.join(dir, "apps", "api"))

      error = assert_raises(Boto::CLI::Error) { add_command(%w[webapi api], cwd: dir).call }
      assert_equal %(directory "apps/api" already exists), error.message
    end
  end

  def test_missing_arguments_raise_usage
    with_solution do |dir|
      [[], ["webapi"]].each do |argv|
        error = assert_raises(Boto::CLI::Error) { add_command(argv, cwd: dir).call }
        assert_equal Boto::CLI::Commands::Add::USAGE, error.message
      end
    end
  end

  def test_missing_botofile_raises
    Dir.mktmpdir do |dir|
      assert_raises(Boto::CLI::Error) { add_command(%w[webapi api], cwd: dir).call }
    end
  end

  def test_missing_gemfile_raises_and_writes_nothing
    with_solution do |dir|
      botofile = read(dir, "Botofile")
      File.delete(File.join(dir, "Gemfile"))

      error = assert_raises(Boto::CLI::Error) { add_command(%w[webapi api], cwd: dir).call }

      assert_equal "Gemfile not found in #{dir}", error.message
      assert_equal botofile, read(dir, "Botofile")
      refute File.exist?(File.join(dir, "apps/api"))
    end
  end
end
