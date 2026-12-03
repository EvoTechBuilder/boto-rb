# frozen_string_literal: true

require "test_helper"
require "support/add_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::AddGemfilesTest < Minitest::Test
  include AddCommandHelpers

  def test_webapi_writes_project_gemfile_with_its_gems
    with_solution do |dir|
      out = StringIO.new
      add_command(%w[webapi api], cwd: dir, out: out).call

      gemfile = read(dir, "apps/api/Gemfile")
      assert_includes gemfile.lines.map(&:chomp), 'gem "boto-rb-security"'
      assert_includes gemfile.lines.map(&:chomp), 'gem "boto-rb-data"'
      assert_includes gemfile, %(gem "sqlite3", "~> 2.0")
      assert_includes out.string, "create apps/api/Gemfile"
    end
  end

  def test_new_solution_leaves_the_root_gemfile_alone
    with_solution do |dir|
      before = read(dir, "Gemfile")
      add_command(%w[webapi api], cwd: dir).call

      assert_equal before, read(dir, "Gemfile")
    end
  end

  def test_new_solution_regenerates_gemfile_projects_and_says_to_bundle
    with_solution do |dir|
      out = StringIO.new
      add_command(%w[webapi api], cwd: dir, out: out).call

      gemfile_projects = read(dir, "Gemfile.projects")
      assert_match(/^gem "boto-rb-security", .*:boto_project_api/, gemfile_projects)
      assert_match(/^gem "sqlite3", .*:boto_project_api/, gemfile_projects)
      assert_includes out.string, "update Gemfile.projects"
      assert_includes out.string, "Run boto bundle to install the project's gems."
      refute_includes out.string, "Run bundle install"
    end
  end

  def test_legacy_solution_keeps_gems_in_the_root_gemfile
    with_solution do |dir|
      File.write(File.join(dir, "Gemfile"), %(source "https://rubygems.org"\n))
      out = StringIO.new
      add_command(%w[webapi api], cwd: dir, out: out).call

      assert_includes read(dir, "Gemfile"), %(gem "boto-rb-data")
      assert_includes out.string, "update Gemfile"
      refute File.exist?(File.join(dir, "apps/api/Gemfile"))
      refute_includes out.string, "Gemfile.projects"
      assert File.file?(File.join(dir, "apps/api/Dockerfile"))
    end
  end
end
