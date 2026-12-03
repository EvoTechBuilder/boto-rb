# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

class Boto::CLI::ProjectGemfileSetupTest < Minitest::Test
  PROJECT = Boto::Project.new(name: "api", template: :webapi, refs: [], line: 1)

  def setup
    @root = Dir.mktmpdir
    @solution = File.join(@root, "shop")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_new_solution_writes_the_project_gemfile_with_its_gems
    new_solution

    assert_equal ["Gemfile", "bin/boto", "bin/console"], setup_for(http: true).write_project_gemfile
    assert_equal ['gem "boto-rb-security"', 'gem "boto-rb-data"', 'gem "sqlite3", "~> 2.0"'], gem_lines("apps/api/Gemfile")
  end

  def test_new_solution_writes_project_bin_scripts_named_after_the_project
    new_solution
    setup_for(http: true).write_project_gemfile
    boto = File.join(@solution, "apps/api/bin/boto")

    assert_includes File.read(boto), %(ENV["BOTO_PROJECT"] = "api")
    assert File.executable?(boto)
    assert File.executable?(File.join(@solution, "apps/api/bin/console"))
  end

  def test_legacy_solution_writes_no_project_bin_scripts
    legacy_solution
    setup_for(http: true).write_project_gemfile

    refute File.exist?(File.join(@solution, "apps/api/bin"))
  end

  def test_new_solution_regenerates_gemfile_projects_and_says_to_bundle
    new_solution
    setup = setup_for(http: true)
    setup.write_project_gemfile

    assert_equal ["update Gemfile.projects", "Run boto bundle to install the project's gems."],
                 setup.regenerate([PROJECT])
    assert_match(/^gem "boto-rb-security", .*:boto_project_api/, File.read(File.join(@solution, "Gemfile.projects")))
  end

  def test_new_solution_has_no_root_gems_to_append
    new_solution

    assert_empty setup_for(http: true).missing_root_gems(database)
  end

  def test_legacy_solution_appends_the_missing_database_gems_to_the_root_gemfile
    legacy_solution
    setup = setup_for(http: true)
    missing = setup.missing_root_gems(database)

    assert_equal %w[boto-rb-data sqlite3], missing.keys
    assert_equal ["update Gemfile", "Run bundle install to install the database gems."], setup.append_root_gems(missing)
    assert_includes File.read(File.join(@solution, "Gemfile")), %(gem "sqlite3")
  end

  def test_legacy_solution_writes_no_project_gemfile_and_no_gemfile_projects
    legacy_solution
    setup = setup_for(http: true)

    assert_empty setup.write_project_gemfile
    assert_empty setup.regenerate([PROJECT])
    refute File.exist?(File.join(@solution, "apps/api/Gemfile"))
    refute File.exist?(File.join(@solution, "Gemfile.projects"))
  end

  def test_library_has_no_database_gems_to_append
    legacy_solution

    assert_empty setup_for(http: false).missing_root_gems(nil)
  end

  def test_append_root_gems_with_nothing_missing_prints_nothing
    legacy_solution

    assert_empty setup_for(http: true).append_root_gems({})
  end

  private

  def new_solution
    Boto::CLI::Commands::New.new(["shop"], out: StringIO.new, err: StringIO.new, cwd: @root).call
  end

  def legacy_solution
    FileUtils.mkdir_p(@solution)
    File.write(File.join(@solution, "Gemfile"), %(source "https://rubygems.org"\n))
  end

  def setup_for(http:)
    Boto::CLI::Gemfiles::ProjectGemfileSetup.new(root: @solution, project: PROJECT, http: http, driver: :sqlite)
  end

  def database = Boto::CLI::DatabaseSetup.new(solution: "shop", project: "api", driver: :sqlite)

  def gem_lines(relative)
    File.readlines(File.join(@solution, relative), chomp: true).grep(/^gem /)
  end
end
