# frozen_string_literal: true

require "test_helper"
require "support/fake_template_gem"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunProjectsTest < Minitest::Test
  include RunCommandHelpers

  def test_runs_only_the_named_project
    assert_equal 0, run_command([BILLING])

    assert_equal [3000], @server.apps_by_port.keys
  end

  def test_library_project_cannot_be_served
    error = assert_raises(Boto::CLI::Error) { run_command([LIBRARY]) }
    assert_equal %(project "#{LIBRARY}" (library) cannot be served), error.message
  end

  def test_unknown_project_raises
    error = assert_raises(Boto::CLI::Error) { run_command(["ghost"]) }
    assert_equal %(unknown project "ghost"), error.message
  end

  def test_boto_project_is_the_default_project
    assert_equal 0, run_command([], env: { "BOTO_PROJECT" => BILLING })

    assert_equal [3000], @server.apps_by_port.keys
  end

  def test_project_argument_wins_over_boto_project
    out = StringIO.new
    assert_equal 0, run_command([WEBAPI], out: out, env: { "BOTO_PROJECT" => BILLING })

    assert_includes out.string, "  #{WEBAPI}  http://127.0.0.1:3000\n"
    refute_includes out.string, BILLING
  end

  def test_empty_boto_project_serves_the_solution
    assert_equal 0, run_command([], env: { "BOTO_PROJECT" => "" })

    assert_equal [3000, 3001], @server.apps_by_port.keys
  end

  def test_unknown_boto_project_raises
    error = assert_raises(Boto::CLI::Error) { run_command([], env: { "BOTO_PROJECT" => "ghost" }) }
    assert_equal %(unknown project "ghost" (from BOTO_PROJECT)), error.message
  end

  def test_solution_without_servable_projects_raises
    Dir.mktmpdir do |root|
      dir = self.class.create_solution(root, [["library", LIBRARY]])

      error = assert_raises(Boto::CLI::Error) { run_command([], cwd: dir) }
      # The list comes from every http template in the bundle, so other gems may add names to it.
      assert_match(/\Ano servable projects \(.*\bwebapi\b.*\)\z/, error.message)
      refute_includes error.message, "library"
    end
  end

  def test_serves_a_project_from_an_http_gem_template
    with_template_gems({ "gemweb" => true }) do
      Dir.mktmpdir do |root|
        dir = self.class.create_solution(root, [["gemweb", "gemrun"]])

        assert_equal 0, run_command(["gemrun"], cwd: dir)
        assert_equal [3000], @server.apps_by_port.keys
      end
    end
  end

  def test_refuses_a_non_http_gem_template
    with_template_gems({ "gemjobs" => false }) do
      Dir.mktmpdir do |root|
        dir = self.class.create_solution(root, [["gemjobs", "gemrun"]])

        error = assert_raises(Boto::CLI::Error) { run_command(["gemrun"], cwd: dir) }
        assert_equal %(project "gemrun" (gemjobs) cannot be served), error.message
      end
    end
  end

  def test_invalid_template_declaration_exits_with_a_message
    # Built before the broken template is active: the shared solution must not depend on test order.
    solution = self.class.solution_dir
    template_gem = FakeTemplateGem.new
    template_gem.write_declaration("broken", %(Boto::Template.define(:broken) { |t| t.folder "nope" }\n))
    template_gem.activate
    err = StringIO.new

    status = Boto::CLI::Runner.new(out: StringIO.new, err: err, cwd: solution).run(%w[run])

    assert_equal 1, status
    assert_equal 1, err.string.lines.size
    assert_match(/\Aboto: .*folder must be one of apps, libs, workers/, err.string)
  ensure
    template_gem&.cleanup
  end

  def test_solution_with_only_a_frontend_has_no_servable_projects
    with_solution([]) do |dir|
      add_spa(dir, refs: false)

      error = assert_raises(Boto::CLI::Error) { run_with_fakes([], cwd: dir) }

      assert_includes error.message, "no servable projects"
    end
  end
end
