# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "json"
require "stringio"
require "tmpdir"
require "yaml"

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

      assert_equal %w[.dockerignore .gitignore .rubocop.yml .ruby-version AGENTS.md Botofile Gemfile Gemfile.projects
                      bin],
                   Dir.children(File.join(cwd, "shop")).sort
    end
  end

  def test_rubocop_config_inherits_the_boto_style_of_the_cli
    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call

      config = YAML.load_file(File.join(cwd, "shop", ".rubocop.yml"))
      assert_equal({ "boto-rb-cli" => "config/rubocop.yml" }, config["inherit_gem"])
    end
  end

  def test_generated_gemfile_declares_rubocop_for_development_and_test
    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call

      gemfile = File.read(File.join(cwd, "shop", "Gemfile"))
      assert_includes gemfile, "group :development, :test do\n  gem \"rubocop\", \"~> 1.93\", require: false\n"
      assert_includes gemfile, %(  gem "rubocop-minitest", "~> 0.41", require: false)
      assert_includes gemfile, %(  gem "rubocop-performance", "~> 1.27", require: false)
    end
  end

  def test_generates_executable_bin_scripts
    Dir.mktmpdir do |cwd|
      out = StringIO.new
      new_command(["shop"], out: out, cwd: cwd).call

      %w[boto dev console setup].each do |script|
        path = File.join(cwd, "shop", "bin", script)
        assert File.executable?(path), "#{script} should be executable"
        assert_includes out.string, "create shop/bin/#{script}\n"
      end
    end
  end

  def test_writes_gemfile_projects_with_only_the_header
    Dir.mktmpdir do |cwd|
      out = StringIO.new
      new_command(["shop"], out: out, cwd: cwd).call

      assert_equal Boto::CLI::Gemfiles::GemfileMerger::HEADER, File.read(File.join(cwd, "shop", "Gemfile.projects"))
      assert_includes out.string, "create shop/Gemfile.projects"
    end
  end

  def test_writes_dockerignore_from_the_solution_template
    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call

      ignore = File.read(File.join(cwd, "shop", ".dockerignore")).lines.map(&:chomp)
      assert_includes ignore, ".env*"
      assert_includes ignore, "!.env.example"
      assert_includes ignore, "**/db/*.sqlite3"
      assert_includes ignore, "**/storage/"
      assert_includes ignore, "**/tmp/"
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

  def test_root_gemfile_loads_gemfile_projects_and_declares_no_project_gems
    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call

      gemfile = File.read(File.join(cwd, "shop", "Gemfile"))
      assert_includes gemfile, %(eval_gemfile "Gemfile.projects")
      refute_includes gemfile, "boto-rb-security"
      refute_includes gemfile, "boto-rb-data"
      refute_includes gemfile, "sqlite3"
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

  def test_gitignore_keeps_the_storage_and_tmp_folders_of_every_app_out_of_git
    Dir.mktmpdir do |cwd|
      new_command(["shop"], cwd: cwd).call

      gitignore = File.read(File.join(cwd, "shop", ".gitignore")).lines.map(&:chomp)
      assert_includes gitignore, "apps/*/storage/"
      assert_includes gitignore, "apps/*/tmp/"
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

      assert_equal :sqlite, Boto::Botofile.load(File.join(cwd, "shop", "Botofile")).database
    end
  end

  def test_database_option_sets_the_botofile_driver
    Dir.mktmpdir do |cwd|
      %w[sqlite postgres].each do |driver|
        new_command(["shop_#{driver}", "--database", driver], cwd: cwd).call

        assert_equal driver.to_sym, Boto::Botofile.load(File.join(cwd, "shop_#{driver}", "Botofile")).database
      end
    end
  end

  def test_invalid_database_lists_the_drivers
    Dir.mktmpdir do |cwd|
      error = assert_raises(Boto::CLI::Error) { new_command(["shop", "--database", "oracle"], cwd: cwd).call }

      assert_equal %(invalid database "oracle", use one of: postgres, sqlite), error.message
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

  def test_dev_container_is_not_created_without_the_option
    Dir.mktmpdir do |cwd|
      new_command(["shop", "--database", "postgres"], cwd: cwd).call

      refute File.exist?(File.join(cwd, "shop", ".devcontainer"))
    end
  end

  def test_dev_container_option_is_listed_in_help
    assert_includes Boto::CLI::Commands::New.help, "--dev-container"
  end

  def test_sqlite_dev_container_builds_from_its_dockerfile
    Dir.mktmpdir do |cwd|
      out = StringIO.new
      new_command(["shop", "--dev-container"], out: out, cwd: cwd).call
      devcontainer = JSON.parse(read_dev_container(cwd, "devcontainer.json"))

      assert_equal({ "dockerfile" => "Dockerfile" }, devcontainer["build"])
      assert_equal "shop", devcontainer["name"]
      assert_equal "bin/setup", devcontainer["postCreateCommand"]
      assert_equal "boto", devcontainer["remoteUser"]
      assert_includes read_dev_container(cwd, "Dockerfile"), "ARG RUBY_VERSION=#{RUBY_VERSION}"
      refute File.exist?(File.join(cwd, "shop", ".devcontainer", "compose.yaml"))
      assert_includes out.string, "create shop/.devcontainer/devcontainer.json\n"
      assert_includes out.string, "create shop/.devcontainer/Dockerfile\n"
    end
  end

  def test_dev_container_forwards_the_ports_of_boto_run_and_listens_on_every_interface
    %w[sqlite postgres].each do |driver|
      Dir.mktmpdir do |cwd|
        new_command(["shop", "--dev-container", "--database", driver], cwd: cwd).call
        devcontainer = JSON.parse(read_dev_container(cwd, "devcontainer.json"))

        assert_equal [3000, 3001, 3002, 3003, 3004, 3900], devcontainer["forwardPorts"], driver
        assert_includes read_dev_container(cwd, "Dockerfile"), "ENV BOTO_HOST=0.0.0.0"
      end
    end
  end

  def test_sqlite_dev_container_installs_no_database_client
    Dir.mktmpdir do |cwd|
      new_command(["shop", "--dev-container"], cwd: cwd).call

      dockerfile = read_dev_container(cwd, "Dockerfile")
      refute_includes dockerfile, "apt-get"
      assert_includes dockerfile, "USER boto"
    end
  end

  def test_postgres_dev_container_runs_the_database_in_compose
    Dir.mktmpdir do |cwd|
      new_command(["shop", "--database", "postgres", "--dev-container"], cwd: cwd).call
      devcontainer = JSON.parse(read_dev_container(cwd, "devcontainer.json"))
      compose = YAML.safe_load(read_dev_container(cwd, "compose.yaml"))

      assert_equal "compose.yaml", devcontainer["dockerComposeFile"]
      assert_equal "app", devcontainer["service"]
      assert_equal "/workspaces/shop", devcontainer["workspaceFolder"]
      refute devcontainer.key?("build")
      assert_equal "postgres:17", compose["services"]["db"]["image"]
      assert_equal "service:db", compose["services"]["app"]["network_mode"]
      assert_equal "postgres", compose["services"]["app"]["environment"]["PGUSER"]
      assert_includes compose["services"]["db"]["volumes"], "postgres-data:/var/lib/postgresql/data"
      assert_includes compose["volumes"].keys, "postgres-data"
      assert_includes read_dev_container(cwd, "Dockerfile"), "postgresql-client"
      assert_includes File.read(File.join(cwd, "shop", ".devcontainer", "compose.yaml")).lines.first, "Development only"
    end
  end

  private

  def read_dev_container(cwd, file)
    File.read(File.join(cwd, "shop", ".devcontainer", file))
  end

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
