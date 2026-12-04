# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "json"
require "stringio"
require "support/fake_template_gem"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::OpenapiCommandTest < Minitest::Test
  SOLUTION_NAME = "docs"
  WEBAPI = "docapi"
  LIBRARY = "doclib"
  VERSIONED = "verapi"
  API_VERSIONS = %w[v1 v2].freeze
  OUTPUT_FILE = "openapi.json"

  # Booting loads the projects with Zeitwerk, so the shared solution is built once for this class.
  def self.solution_dir
    @solution_dir ||= create_solution(Dir.mktmpdir)
                      .tap { |dir| Minitest.after_run { FileUtils.remove_entry(File.dirname(dir)) } }
  end

  def self.create_solution(root)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::New.new([SOLUTION_NAME], cwd: root, **quiet).call
    dir = File.join(root, SOLUTION_NAME)
    Boto::CLI::Commands::Add.new(["webapi", WEBAPI], cwd: dir, **quiet).call
    Boto::CLI::Commands::Add.new(["library", LIBRARY], cwd: dir, **quiet).call
    add_versioned_project(dir, quiet)
    dir
  end

  # One endpoint in each version folder, so the version documents differ from the complete one.
  def self.add_versioned_project(dir, quiet)
    Boto::CLI::Commands::Add.new(["webapi", VERSIONED], cwd: dir, **quiet).call
    API_VERSIONS.each do |version|
      argv = ["endpoint", VERSIONED, "#{version}/products/show", "--skip-tests"]
      Boto::CLI::Commands::Generate.new(argv, cwd: dir, **quiet).call
    end
  end

  def teardown
    FileUtils.rm_f(File.join(self.class.solution_dir, OUTPUT_FILE))
  end

  def test_unwritable_output_is_a_usage_error
    error = assert_raises(Boto::CLI::Error) { run_command(["docapi", "-o", "missing_dir/openapi.json"]) }
    assert_includes error.message, "cannot write missing_dir/openapi.json"
  end

  def test_prints_the_openapi_document_as_json
    out = StringIO.new
    assert_equal 0, run_command([WEBAPI], out: out)

    document = JSON.parse(out.string)
    assert_equal "3.1.0", document["openapi"]
    assert_equal WEBAPI, document.dig("info", "title")
    assert_equal "0.1.0", document.dig("info", "version")
    assert_empty document["paths"]
  end

  def test_api_version_option_sets_the_info_version
    out = StringIO.new
    assert_equal 0, run_command([WEBAPI, "--api-version", "2.0.0"], out: out)

    assert_equal "2.0.0", JSON.parse(out.string).dig("info", "version")
  end

  def test_output_option_writes_the_file_relative_to_cwd
    out = StringIO.new
    assert_equal 0, run_command([WEBAPI, "-o", OUTPUT_FILE], out: out)

    assert_equal "write #{OUTPUT_FILE}\n", out.string
    document = JSON.parse(File.read(File.join(self.class.solution_dir, OUTPUT_FILE)))
    assert_equal WEBAPI, document.dig("info", "title")
  end

  def test_output_option_writes_the_file_relative_to_the_folder_typed_in
    folder = File.join(self.class.solution_dir, "apps", WEBAPI)
    assert_equal 0, run_command([WEBAPI, "-o", OUTPUT_FILE], invoked_from: folder)

    assert File.exist?(File.join(folder, OUTPUT_FILE))
  ensure
    FileUtils.rm_f(File.join(folder, OUTPUT_FILE))
  end

  def test_library_project_has_no_endpoints
    error = assert_raises(Boto::CLI::Error) { run_command([LIBRARY]) }
    assert_equal %(project "#{LIBRARY}" (library) has no endpoints), error.message
  end

  def test_unknown_project_raises
    error = assert_raises(Boto::CLI::Error) { run_command(["ghost"]) }
    assert_equal %(unknown project "ghost"), error.message
  end

  def test_boto_project_is_the_default_project
    out = StringIO.new
    assert_equal 0, run_command([], out: out, env: { "BOTO_PROJECT" => WEBAPI })

    assert_equal WEBAPI, JSON.parse(out.string).dig("info", "title")
  end

  def test_project_argument_wins_over_boto_project
    out = StringIO.new
    assert_equal 0, run_command([VERSIONED], out: out, env: { "BOTO_PROJECT" => WEBAPI })

    assert_equal VERSIONED, JSON.parse(out.string).dig("info", "title")
  end

  def test_unknown_boto_project_raises
    error = assert_raises(Boto::CLI::Error) { run_command([], env: { "BOTO_PROJECT" => "ghost" }) }
    assert_equal %(unknown project "ghost" (from BOTO_PROJECT)), error.message
  end

  def test_missing_project_raises_usage
    error = assert_raises(Boto::CLI::Error) { run_command([]) }
    assert_equal Boto::CLI::Commands::Openapi::USAGE, error.message
  end

  def test_invalid_option_raises
    error = assert_raises(Boto::CLI::Error) { run_command(["--bogus"]) }
    assert_includes error.message, "--bogus"
  end

  def test_http_gem_template_is_documented
    with_gem_project(http: true) do |dir|
      out = StringIO.new
      assert_equal 0, run_command(["gemdoc"], out: out, cwd: dir)

      assert_equal "gemdoc", JSON.parse(out.string).dig("info", "title")
    end
  end

  def test_non_http_gem_template_has_no_endpoints
    with_gem_project(http: false) do |dir|
      error = assert_raises(Boto::CLI::Error) { run_command(["gemdoc"], cwd: dir) }
      assert_equal %(project "gemdoc" (gemjobs) has no endpoints), error.message
    end
  end

  def test_full_document_keeps_the_prefixed_paths_of_every_version
    out = StringIO.new
    assert_equal 0, run_command([VERSIONED], out: out)

    assert_equal %w[/v1/products/{id} /v2/products/{id}], JSON.parse(out.string)["paths"].keys.sort
  end

  def test_api_option_prints_only_that_version
    out = StringIO.new
    assert_equal 0, run_command([VERSIONED, "--api", "v2"], out: out)

    document = JSON.parse(out.string)
    assert_equal "v2", document.dig("info", "version")
    refute document.key?("servers")
    assert_equal ["/v2/products/{id}"], document["paths"].keys
  end

  def test_api_option_writes_the_version_document_to_a_file
    out = StringIO.new
    assert_equal 0, run_command([VERSIONED, "--api", "v1", "-o", OUTPUT_FILE], out: out)

    document = JSON.parse(File.read(File.join(self.class.solution_dir, OUTPUT_FILE)))
    assert_equal "v1", document.dig("info", "version")
  end

  def test_unknown_api_version_lists_the_available_ones
    error = assert_raises(Boto::CLI::Error) { run_command([VERSIONED, "--api", "v9"]) }
    assert_equal %(unknown API version "v9" for #{VERSIONED} (available: v1, v2)), error.message
  end

  def test_project_without_api_versions_says_none
    error = assert_raises(Boto::CLI::Error) { run_command([WEBAPI, "--api", "v1"]) }
    assert_equal %(unknown API version "v1" for #{WEBAPI} (available: none)), error.message
  end

  def test_api_option_refuses_api_version_option
    error = assert_raises(Boto::CLI::Error) { run_command([VERSIONED, "--api", "v2", "--api-version", "2.0.0"]) }
    assert_equal "--api-version only applies to the full document", error.message
  end

  def test_runner_help_lists_the_command
    out = StringIO.new
    Boto::CLI::Runner.new(out: out, err: StringIO.new, cwd: self.class.solution_dir).run(["help"])

    assert_match(/^  openapi +#{Regexp.escape(Boto::CLI::Commands::Openapi::SUMMARY)}$/, out.string)
  end

  private

  def run_command(argv, out: StringIO.new, cwd: self.class.solution_dir, env: {}, invoked_from: nil)
    Boto::CLI::Commands::Openapi.new(argv, out: out, err: StringIO.new, cwd: cwd, env: env,
                                           invoked_from: invoked_from).call
  end

  # A fresh solution with one project from a fake gem template ("gemjobs" when not http), named "gemdoc".
  def with_gem_project(http:)
    template = http ? "gemweb" : "gemjobs"
    template_gem = FakeTemplateGem.new
    template_gem.declare(template, http: http, files: Boto::CLI::Generators::Base.official_dir("webapi"))
    template_gem.activate
    Dir.mktmpdir do |root|
      dir = self.class.create_solution(root)
      Boto::CLI::Commands::Add.new([template, "gemdoc"], cwd: dir, out: StringIO.new, err: StringIO.new).call
      yield dir
    end
  ensure
    template_gem&.cleanup
  end
end
