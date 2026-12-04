# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class Boto::CLI::Warnings::ProjectLockfileTest < Minitest::Test
  PROJECT = "sales"
  MESSAGE = "sales: apps/sales/Gemfile.lock is never read: the solution has a single Gemfile.lock at the root; " \
            "delete it and run boto bundle"

  def test_lockfile_in_the_project_folder_gets_the_warning
    assert_equal [MESSAGE], warnings_for(lockfile: true)
  end

  def test_project_without_lockfile_has_no_warnings
    assert_empty warnings_for(lockfile: false)
  end

  private

  def warnings_for(lockfile:)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "Gemfile.lock"), "") if lockfile
      Boto::CLI::Warnings::ProjectLockfile.new(project: project, dir: dir).warnings
    end
  end

  def project
    Boto::Project.new(name: PROJECT, template: :webapi, refs: [], line: 1)
  end
end
