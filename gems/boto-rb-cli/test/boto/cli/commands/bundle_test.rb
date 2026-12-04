# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::BundleCommandTest < Minitest::Test
  BOTOFILE = <<~BOTOFILE
    solution "loja"
    project "pedidos", template: :webapi
    project "dominio", template: :library
  BOTOFILE
  ROOT_GEMFILE = <<~GEMFILE
    source "https://rubygems.org"
    gem "boto-rb"
    eval_gemfile "Gemfile.projects"
  GEMFILE
  PEDIDOS_GEMFILE = %(gem "stripe"\n)
  DOMINIO_GEMFILE = %(gem "money", "~> 6.19"\n)

  # Stands in for the real process runner, so the tests never run bundle.
  class FakeRunner
    attr_reader :calls

    def initialize(result: true)
      @result = result
      @calls = []
    end

    def call(command, chdir:)
      @calls << [command, chdir]
      @result
    end
  end

  def setup
    @cwd = Dir.mktmpdir
    write_solution
    @out = StringIO.new
    @err = StringIO.new
  end

  def teardown
    FileUtils.remove_entry(@cwd)
  end

  def test_generates_the_file_reports_changes_and_runs_bundle_install
    runner = FakeRunner.new

    assert_equal 0, bundle([], runner).call
    assert_includes @out.string, "Gemfile.projects updated:\n  + money\n  + stripe\n"
    assert_includes File.read(File.join(@cwd, "Gemfile.projects")), %(gem "stripe")
    assert_equal [[["bundle", "install"], @cwd]], runner.calls
  end

  def test_passes_arguments_to_bundle
    runner = FakeRunner.new

    assert_equal 0, bundle(%w[update stripe], runner).call
    assert_equal [[["bundle", "update", "stripe"], @cwd]], runner.calls
  end

  def test_second_run_reports_up_to_date_and_keeps_the_file
    bundle([], FakeRunner.new).call
    content = File.read(File.join(@cwd, "Gemfile.projects"))
    @out = StringIO.new

    bundle([], FakeRunner.new).call
    assert_equal "Gemfile.projects is up to date\n", @out.string
    assert_equal content, File.read(File.join(@cwd, "Gemfile.projects"))
  end

  def test_conflict_raises_without_writing_or_running_bundle
    write_solution(pedidos: %(gem "rack", "~> 3.1"\n), dominio: %(gem "rack", "~> 3.0.0"\n))
    runner = FakeRunner.new

    assert_raises(Boto::CLI::Gemfiles::GemfileConflict) { bundle([], runner).call }
    refute File.exist?(File.join(@cwd, "Gemfile.projects"))
    assert_empty runner.calls
  end

  def test_failed_bundle_returns_failure
    assert_equal 1, bundle([], FakeRunner.new(result: false)).call
  end

  # The tests run under bundle exec, so RUBYOPT loads bundler/setup; the child bundle must start without it.
  def test_default_runner_drops_the_bundler_setup_of_this_process
    probe = ["ruby", "-e", 'exit(!ENV["RUBYOPT"].to_s.include?("bundler/setup"))']

    Dir.mktmpdir do |dir|
      assert Boto::CLI::Commands::Bundle::DEFAULT_PROCESS_RUNNER.call(probe, chdir: dir)
    end
  end

  private

  def bundle(argv, runner)
    Boto::CLI::Commands::Bundle.new(argv, out: @out, err: @err, cwd: @cwd, process_runner: runner)
  end

  def write_solution(pedidos: PEDIDOS_GEMFILE, dominio: DOMINIO_GEMFILE)
    write("Botofile", BOTOFILE)
    write("Gemfile", ROOT_GEMFILE)
    write("apps/pedidos/Gemfile", pedidos)
    write("libs/dominio/Gemfile", dominio)
  end

  def write(relative_path, content)
    path = File.join(@cwd, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
