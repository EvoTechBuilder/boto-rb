# frozen_string_literal: true

require "test_helper"
require "support/add_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::AddDockerfileTest < Minitest::Test
  include AddCommandHelpers

  def test_webapi_generates_dockerfile_with_the_project_and_the_solution_ruby
    with_solution do |dir|
      File.write(File.join(dir, ".ruby-version"), "3.4.5\n")
      add_command(%w[webapi api], cwd: dir).call

      dockerfile = read(dir, "apps/api/Dockerfile")
      assert_includes dockerfile, "ARG RUBY_VERSION=3.4.5\n"
      assert_includes dockerfile, "ARG PROJECT=api\n"
      assert_includes dockerfile, "docker build -f apps/api/Dockerfile -t api ."
      assert_includes dockerfile.partition("FROM ").last, "ARG PROJECT\n"
      assert_includes dockerfile, "USER boto"
      assert_includes dockerfile, "BUNDLE_APP_CONFIG=/app/.bundle"
      assert_includes dockerfile, "target=/root/.bundle/config"
      assert_no_template_leftovers(File.join(dir, "apps", "api"))
    end
  end

  def test_dockerfile_installs_libpq_only_with_postgres
    with_solution(database: "postgres") do |dir|
      add_command(%w[webapi api], cwd: dir).call

      dockerfile = read(dir, "apps/api/Dockerfile")
      assert_includes dockerfile, "libpq-dev"
      assert_includes dockerfile, "libpq5"
    end
  end

  def test_dockerfile_installs_no_database_packages_with_sqlite
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      dockerfile = read(dir, "apps/api/Dockerfile")
      refute_includes dockerfile, "libpq"
      refute_includes dockerfile, "libmariadb"
      assert_includes dockerfile, "build-essential"
    end
  end

  def test_missing_dockerignore_is_created_from_the_template
    with_solution do |dir|
      File.delete(File.join(dir, ".dockerignore"))
      out = StringIO.new
      add_command(%w[webapi api], cwd: dir, out: out).call

      assert_includes read(dir, ".dockerignore"), "**/db/*.sqlite3\n"
      assert_includes out.string, "create .dockerignore"
    end
  end

  def test_existing_dockerignore_is_kept
    with_solution do |dir|
      File.write(File.join(dir, ".dockerignore"), "mine\n")
      add_command(%w[webapi api], cwd: dir).call

      assert_equal "mine\n", read(dir, ".dockerignore")
    end
  end
end
