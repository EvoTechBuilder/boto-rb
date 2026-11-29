# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::NewCommandTest < Minitest::Test
  def test_creates_loadable_solution
    Dir.mktmpdir do |cwd|
      out = StringIO.new
      assert_equal 0, new_command(["shop"], out: out, cwd: cwd).call

      solution = Boto::Botofile.load(File.join(cwd, "shop", "Botofile"))
      assert_equal "shop", solution.name
      assert_includes out.string, "create shop/Botofile"
      assert_includes out.string, "Next: cd shop && boto add webapi api"
    end
  end

  def test_creates_only_root_files
    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call

      assert_equal %w[.gitignore .ruby-version AGENTS.md Botofile Gemfile], Dir.children(File.join(cwd, "shop")).sort
    end
  end

  def test_writes_an_agents_md_for_coding_agents
    Dir.mktmpdir do |cwd|
      new_command(["shop", "--database", "postgres"], cwd: cwd).call
      agents = File.read(File.join(cwd, "shop", "AGENTS.md"))

      assert agents.start_with?("# shop\n")
      assert_includes agents, "Boto #{Boto::CLI::VERSION}"
      assert_includes agents, "The default database is postgres"
      assert_includes agents, "boto g model"
      refute_includes agents, "<%"
    end
  end

  def test_generates_gemfile_with_boto_security
    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call

      assert_includes File.read(File.join(cwd, "shop", "Gemfile")), %(gem "boto-rb-security")
    end
  end

  def test_generated_gemfile_includes_minitest_for_project_tests
    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call

      assert_includes File.read(File.join(cwd, "shop", "Gemfile")), %(gem "minitest")
    end
  end

  def test_existing_directory_raises
    Dir.mktmpdir do |cwd|
      Dir.mkdir(File.join(cwd, "shop"))
      error = assert_raises(Boto::CLI::Error) { new_command(["shop"], cwd: cwd).call }
      assert_equal %(directory "shop" already exists), error.message
    end
  end

  def test_invalid_name_raises
    Dir.mktmpdir do |cwd|
      ["Shop", "../x", "1shop", ""].each do |name|
        error = assert_raises(Boto::CLI::Error) { new_command([name], cwd: cwd).call }
        assert_equal %(invalid solution name "#{name}"), error.message
      end
    end
  end

  def test_missing_name_raises_usage
    Dir.mktmpdir do |cwd|
      error = assert_raises(Boto::CLI::Error) { new_command([], cwd: cwd).call }
      assert_equal "Usage: boto new <name>", error.message
    end
  end

  def test_gitignore_lists_env_files_but_not_the_example
    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call

      gitignore = File.read(File.join(cwd, "shop", ".gitignore"))
      assert_includes gitignore.lines.map(&:chomp), ".env.*"
      assert_includes gitignore.lines.map(&:chomp), "!.env.example"
    end
  end

  def test_git_ignores_env_files_in_subfolders_and_keeps_the_example
    skip "git is not installed" unless system("git", "--version", out: File::NULL, err: File::NULL)

    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call
      repo = File.join(cwd, "shop")
      system("git", "init", "-q", repo, out: File::NULL, err: File::NULL)
      touch_all(repo, %w[.env .env.local .env.development apps/x/.env.test.local .env.example])

      assert_equal %w[.env .env.local .env.development apps/x/.env.test.local],
                   ignored_paths(repo, %w[.env .env.local .env.development apps/x/.env.test.local .env.example])
    end
  end

  def test_default_database_is_sqlite
    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call

      gemfile = File.read(File.join(cwd, "shop", "Gemfile"))
      assert_includes gemfile, %(gem "boto-rb-data", "~> #{Boto::CLI::VERSION}", require: "boto/database")
      assert_includes gemfile, %(gem "sqlite3", "~> 2.0")
      refute_includes gemfile, %(gem "pg")
      assert_equal :sqlite, Boto::Botofile.load(File.join(cwd, "shop", "Botofile")).database
    end
  end

  def test_database_option_sets_the_driver_gem_and_the_botofile
    Dir.mktmpdir do |cwd|
      { "sqlite" => %(gem "sqlite3", "~> 2.0"), "mysql" => %(gem "mysql2", "~> 0.5") }.each do |driver, line|
        new_command(["shop_#{driver}", "--database", driver], cwd: cwd).call

        assert_includes File.read(File.join(cwd, "shop_#{driver}", "Gemfile")), line
        assert_equal driver.to_sym, Boto::Botofile.load(File.join(cwd, "shop_#{driver}", "Botofile")).database
      end
    end
  end

  def test_database_option_does_not_add_other_drivers
    Dir.mktmpdir do |cwd|
      new_command(["shop", "--database", "sqlite"], cwd: cwd).call

      gemfile = File.read(File.join(cwd, "shop", "Gemfile"))
      refute_includes gemfile, %(gem "pg")
      refute_includes gemfile, %(gem "mysql2")
    end
  end

  def test_invalid_database_lists_the_drivers
    Dir.mktmpdir do |cwd|
      error = assert_raises(Boto::CLI::Error) { new_command(["shop", "--database", "oracle"], cwd: cwd).call }

      assert_equal %(invalid database "oracle", use one of: postgres, sqlite, mysql), error.message
      refute File.exist?(File.join(cwd, "shop"))
    end
  end

  def test_gitignore_ignores_sqlite_files_of_every_folder
    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call

      lines = File.read(File.join(cwd, "shop", ".gitignore")).lines.map(&:chomp)
      %w[apps libs workers].each { |folder| assert_includes lines, "#{folder}/*/db/*.sqlite3" }
    end
  end

  private

  def touch_all(repo, relatives)
    relatives.each do |relative|
      path = File.join(repo, relative)
      FileUtils.mkdir_p(File.dirname(path))
      FileUtils.touch(path)
    end
  end

  # git check-ignore -q exits 0 for each ignored path; the paths are listed in the order given.
  def ignored_paths(repo, relatives)
    relatives.select do |relative|
      system("git", "-C", repo, "check-ignore", "-q", relative, out: File::NULL, err: File::NULL)
    end
  end

  def new_command(argv, cwd:, out: StringIO.new)
    Boto::CLI::Commands::New.new(argv, out: out, err: StringIO.new, cwd: cwd)
  end
end
