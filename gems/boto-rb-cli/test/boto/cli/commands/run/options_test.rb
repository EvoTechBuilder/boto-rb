# frozen_string_literal: true

require "test_helper"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunOptionsTest < Minitest::Test
  include RunCommandHelpers

  def test_boto_host_sets_the_host_and_the_option_wins
    assert_equal 0, run_command([], env: { "BOTO_HOST" => "0.0.0.0" })
    assert_equal "0.0.0.0", @server.host

    assert_equal 0, run_command(%w[--host 127.0.0.2], env: { "BOTO_HOST" => "0.0.0.0" })
    assert_equal "127.0.0.2", @server.host

    assert_equal 0, run_command([], env: { "BOTO_HOST" => "" })
    assert_equal HOST, @server.host
  end

  def test_port_and_host_options_are_passed_to_the_server
    assert_equal 0, run_command(%w[--port 4000 --host 0.0.0.0])

    assert_equal [4000, 4001], @server.apps_by_port.keys
    assert_equal "0.0.0.0", @server.host
  end

  def test_first_line_names_the_solution_root_when_run_from_a_folder_inside_it
    out = StringIO.new
    root = self.class.solution_dir

    assert_equal 0, run_command([], cwd: root, out: out, invoked_from: File.join(root, "notes"))
    assert_equal "Solution at #{root}\n", out.string.lines.first
  end

  def test_no_root_line_when_run_from_the_root
    out = StringIO.new

    assert_equal 0, run_command([], cwd: self.class.solution_dir, out: out)
    refute_includes out.string, "Solution at"
  end

  def test_invalid_option_raises
    error = assert_raises(Boto::CLI::Error) { run_command(["--bogus"]) }
    assert_includes error.message, "--bogus"
  end

  def test_more_than_one_project_raises_usage
    error = assert_raises(Boto::CLI::Error) { run_command([WEBAPI, BILLING]) }
    assert_equal "Usage: boto run [project] [--port N] [--host H]", error.message
  end

  def test_invalid_port_raises
    error = assert_raises(Boto::CLI::Error) { run_command(%w[--port 0]) }
    assert_equal %(invalid port "0"), error.message
  end

  def test_help_lists_no_reload
    out = StringIO.new
    runner = Boto::CLI::Runner.new(out: out, err: StringIO.new, cwd: self.class.solution_dir)

    assert_equal 0, runner.run(%w[help run])
    assert_includes out.string, "--no-reload"
  end
end
