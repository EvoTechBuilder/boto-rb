# frozen_string_literal: true

require "test_helper"
require "support/storage_config_helpers"
require "open3"

class Boto::CLI::Warnings::StorageConfig::RootIgnoredTest < Minitest::Test
  include StorageConfigHelpers

  MESSAGE = "orders: the root storage of local is inside the solution and git does not ignore it " \
            "(add apps/orders/storage/ to .gitignore)"
  MISSING_GIT_RUNNER = ->(*_args) { raise Errno::ENOENT }
  IGNORE_RULE = "apps/*/storage/\n"

  def test_disk_root_inside_the_solution_and_not_ignored_warns
    require_git
    Dir.mktmpdir do |root|
      git(root, "init", "-q")
      assert_equal [MESSAGE], warnings_for(root, LOCAL_DISK)
    end
  end

  def test_disk_root_ignored_by_gitignore_is_quiet
    require_git
    Dir.mktmpdir do |root|
      git(root, "init", "-q")
      write(root, ".gitignore", IGNORE_RULE)
      assert_empty warnings_for(root, LOCAL_DISK)
    end
  end

  def test_absolute_root_outside_the_solution_is_quiet
    require_git
    Dir.mktmpdir do |root|
      git(root, "init", "-q")
      assert_empty warnings_for(root, "local:\n  service: Disk\n  root: /var/data\n")
    end
  end

  def test_outside_a_git_repository_is_quiet
    Dir.mktmpdir { |root| assert_empty warnings_for(root, LOCAL_DISK) }
  end

  def test_missing_git_binary_is_quiet
    Dir.mktmpdir { |root| assert_empty warnings_for(root, LOCAL_DISK, runner: MISSING_GIT_RUNNER) }
  end

  private

  def warnings_for(root, text, runner: Open3.method(:capture2e))
    services = services_in(root, orders, text)
    Boto::CLI::Warnings::StorageConfig::RootIgnored.new(project: orders, root: root, services: services,
                                                        runner: runner).warnings
  end

  def require_git
    skip "git is not installed" unless system("git", "--version", out: File::NULL, err: File::NULL)
  end

  def git(root, *args)
    system("git", "-C", root, *args, out: File::NULL, err: File::NULL)
  end
end
