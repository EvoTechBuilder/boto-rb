# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::ProjectsGemfileTest < Minitest::Test
  TELEMETRY_LINE = /^gem "boto-rb-telemetry", "~> [\d.]+", group: \[:boto_project_painel\]$/
  ROOT_GEMFILE = <<~GEMFILE
    source "https://rubygems.org"
    gem "boto-rb"
    eval_gemfile "Gemfile.projects"
  GEMFILE

  def setup
    @root = Dir.mktmpdir
    write("Gemfile", ROOT_GEMFILE)
    write("apps/pedidos/Gemfile", %(gem "money", "~> 6.19"\n))
    write("libs/dominio/Gemfile", %(gem "money", "~> 6.19"\ngem "stripe"\n))
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_expected_merges_the_gems_of_every_project_in_one_line_per_gem
    lines = expected.lines(chomp: true).grep(/\Agem /)

    assert_equal [
      %(gem "money", "~> 6.19", group: [:boto_project_dominio, :boto_project_pedidos]),
      %(gem "stripe", group: [:boto_project_dominio])
    ], lines
  end

  def test_a_project_gets_a_group_only_when_it_has_a_gemfile
    write("apps/painel/Gemfile", %(gem "boto-rb-telemetry"\n))
    gemfile = Boto::CLI::Gemfiles::ProjectsGemfile.new(root: @root, projects: [project("painel", :spa), dominio])

    assert_match TELEMETRY_LINE, gemfile.expected

    FileUtils.rm(File.join(@root, "apps/painel/Gemfile"))
    refute_includes Boto::CLI::Gemfiles::ProjectsGemfile.new(root: @root, projects: [project("painel", :spa)]).expected,
                    "boto_project_painel"
  end

  def test_current_is_nil_without_the_file
    assert_nil gemfile.current
  end

  def test_write_creates_the_file_that_current_reads_back
    gemfile.write("gem \"x\"\n")

    assert_equal File.join(@root, "Gemfile.projects"), gemfile.path
    assert_equal "gem \"x\"\n", gemfile.current
  end

  def test_enabled_when_the_root_gemfile_loads_it
    write("Gemfile", %(source "https://rubygems.org"\n\neval_gemfile "Gemfile.projects"\n))

    assert Boto::CLI::Gemfiles::ProjectsGemfile.enabled?(@root)
  end

  # A terminal with LANG=C reads files as US-ASCII: an accent in a comment used to raise ArgumentError.
  def test_enabled_reads_an_accented_gemfile_under_a_us_ascii_locale
    write("Gemfile", %(# Gems da solução\neval_gemfile "Gemfile.projects"\n))
    previous = Encoding.default_external
    silence_warnings { Encoding.default_external = Encoding::US_ASCII }

    assert Boto::CLI::Gemfiles::ProjectsGemfile.enabled?(@root)
  ensure
    silence_warnings { Encoding.default_external = previous }
  end

  def test_not_enabled_in_a_legacy_solution_or_without_a_gemfile
    write("Gemfile", %(source "https://rubygems.org"\n))
    refute Boto::CLI::Gemfiles::ProjectsGemfile.enabled?(@root)

    FileUtils.rm(File.join(@root, "Gemfile"))
    refute Boto::CLI::Gemfiles::ProjectsGemfile.enabled?(@root)
  end

  private

  def expected = gemfile.expected

  def gemfile
    @gemfile ||= Boto::CLI::Gemfiles::ProjectsGemfile.new(root: @root, projects: [pedidos, dominio])
  end

  def pedidos = project("pedidos", :webapi)

  def silence_warnings
    verbose = $VERBOSE
    $VERBOSE = nil
    yield
  ensure
    $VERBOSE = verbose
  end

  def dominio = project("dominio", :library)

  def project(name, template)
    Boto::Project.new(name: name, template: template, refs: [], line: 1)
  end

  def write(relative_path, content)
    path = File.join(@root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
