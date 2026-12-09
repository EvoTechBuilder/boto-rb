# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

class Boto::CLI::ReloadSetupTest < Minitest::Test
  API = "api"
  API_DIR = File.join("apps", API)
  WEBAPI = %(project "#{API}", template: :webapi\n)
  GEMFILE = "Gemfile"
  NO_SOLUTION = -> { raise "the solution was not expected to load in this test" }

  def setup
    @root = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_code_patterns_cover_the_code_folders_config_and_env_files
    patterns = reload_setup.code_patterns(solution(WEBAPI))
    dir = File.join(@root, API_DIR)

    assert_includes patterns, File.join(dir, "endpoints", "**/*.rb")
    assert_includes patterns, File.join(dir, "config", "**/*.rb")
    assert_includes patterns, File.join(dir, ".env*")
  end

  def test_a_declared_folder_is_watched_under_its_own_path
    text = %(project "#{API}", template: :webapi, paths: { models: "domain/models" }\n)
    patterns = reload_setup.code_patterns(solution(text))

    assert_includes patterns, File.join(@root, API_DIR, "domain/models", "**/*.rb")
  end

  def test_a_web_project_watches_its_templates_styles_and_scripts
    src = File.join(@root, API_DIR, "src")
    FileUtils.mkdir_p(src)
    patterns = reload_setup.code_patterns(solution(%(project "#{API}", template: :web\n)))

    assert_includes patterns, File.join(src, "views", "**/*.{erb,css,js}")
    assert_includes patterns, File.join(src, "assets", "**/*.{erb,css,js}")
    assert_includes patterns, File.join(src, "helpers", "**/*.{erb,css,js}")
  end

  def test_a_web_project_watches_the_ruby_of_its_components_and_of_its_views_as_code
    src = File.join(@root, API_DIR, "src")
    FileUtils.mkdir_p(src)
    patterns = reload_setup.code_patterns(solution(%(project "#{API}", template: :web\n)))

    assert_includes patterns, File.join(src, "components", "**/*.rb")
    assert_includes patterns, File.join(src, "views", "**/*.rb")
  end

  def test_a_webapi_project_watches_no_templates
    patterns = reload_setup.code_patterns(solution(WEBAPI))

    refute(patterns.any? { _1.include?("{erb,css,js}") })
  end

  def test_manifest_watchers_are_keyed_by_the_files_that_restart_the_run
    watchers = reload_setup.manifest_watchers

    assert_equal [Boto::CLI::Command::BOTOFILE_NAME, GEMFILE, Boto::CLI::Server::Reloader::SOLUTION_ENV],
                 watchers.keys
  end

  def test_a_gemfile_change_is_seen_by_its_watcher
    path = File.join(@root, GEMFILE)
    File.write(path, "source 'https://rubygems.org'\n")
    File.utime(Time.at(1), Time.at(1), path)
    watcher = reload_setup.manifest_watchers.fetch(GEMFILE)

    refute_predicate watcher, :changed?

    File.utime(Time.at(2), Time.at(2), path)

    assert_predicate watcher, :changed?
  end

  private

  def reload_setup
    Boto::CLI::Server::ReloadSetup.new(cwd: @root, out: StringIO.new, err: StringIO.new, env: {},
                                       load_solution: NO_SOLUTION)
  end

  def solution(projects)
    Boto::Botofile.parse(%(solution "shop"\n#{projects}), path: "Botofile")
  end
end
