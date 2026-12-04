# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::SolutionRootTest < Minitest::Test
  SolutionRoot = Boto::CLI::Workspace::SolutionRoot
  FakeProject = Struct.new(:name, :path)
  ROOT = "/shop"
  PROJECTS = [
    FakeProject.new("sales", "apps/sales"),
    FakeProject.new("sales2", "apps/sales2"),
    FakeProject.new("outer", "apps/outer"),
    FakeProject.new("inner", "apps/outer/inner"),
    FakeProject.new("domain", "libs/domain")
  ].freeze

  def setup
    @root = Dir.mktmpdir
    File.write(File.join(@root, "Botofile"), "")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_finds_the_root_from_its_own_folder
    assert_equal @root, SolutionRoot.find(@root)
  end

  def test_finds_the_root_two_levels_up
    folder = File.join(@root, "apps/sales/endpoints")
    FileUtils.mkdir_p(folder)

    assert_equal @root, SolutionRoot.find(folder)
  end

  def test_returns_nil_outside_a_solution
    Dir.mktmpdir { |outside| assert_nil SolutionRoot.find(outside) }
  end

  def test_project_for_its_own_folder
    assert_equal "sales", SolutionRoot.project_for(PROJECTS, root: ROOT, dir: "/shop/apps/sales")
  end

  def test_project_for_a_subfolder
    assert_equal "sales", SolutionRoot.project_for(PROJECTS, root: ROOT, dir: "/shop/apps/sales/endpoints")
  end

  def test_project_for_a_folder_that_only_shares_a_prefix_is_not_matched
    assert_equal "sales2", SolutionRoot.project_for(PROJECTS, root: ROOT, dir: "/shop/apps/sales2")
    assert_nil SolutionRoot.project_for(PROJECTS.first(1), root: ROOT, dir: "/shop/apps/sales2")
  end

  def test_project_for_a_nested_folder_picks_the_deepest_project
    assert_equal "inner", SolutionRoot.project_for(PROJECTS, root: ROOT, dir: "/shop/apps/outer/inner/x")
  end

  def test_project_for_a_folder_without_project_is_nil
    assert_nil SolutionRoot.project_for(PROJECTS, root: ROOT, dir: "/shop/libs")
    assert_nil SolutionRoot.project_for(PROJECTS, root: ROOT, dir: "/shop/workers/jobs")
  end
end
