# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::Warnings::LoadedFoldersTest < Minitest::Test
  PROJECT = "pedidos"
  UTILS_MESSAGE = "pedidos: utils/ is loaded as Pedidos::Utils (0.28); add it to paths ignore: if it is not code"
  SRC_UTILS_MESSAGE = "pedidos: src/utils/ is loaded as Pedidos::Utils (0.28); add it to paths ignore: if it is not code"

  def test_unlisted_top_level_folder_warns
    assert_equal [UTILS_MESSAGE], warnings_for(%w[endpoints utils])
  end

  def test_default_folders_do_not_warn
    assert_empty warnings_for(%w[endpoints models operations schemas middlewares repositories components])
  end

  def test_the_folders_of_the_job_generators_do_not_warn
    assert_empty warnings_for(%w[jobs steps readers processors writers])
  end

  def test_views_folder_does_not_warn
    assert_empty warnings_for(%w[views])
  end

  def test_reserved_folders_do_not_warn
    assert_empty warnings_for(%w[config test bin scripts db])
  end

  def test_declared_folder_and_its_parent_do_not_warn
    assert_empty warnings_for(%w[domain], paths: { models: "domain/models" })
  end

  def test_an_empty_folder_does_not_warn
    assert_empty warnings_for([], empty: %w[models], paths: { models: "domain/models" })
  end

  def test_folder_holding_the_declared_migrations_does_not_warn
    assert_empty warnings_for(%w[infra/db/migrations], paths: { migrations: "infra/db/migrations" })
  end

  def test_folder_declared_as_a_path_is_not_listed_as_unlisted
    assert_empty warnings_for(%w[infra], paths: { repositories: "infra/repositories" })
  end

  def test_ignored_folder_does_not_warn
    assert_empty warnings_for(%w[utils], paths: { ignore: %w[utils] })
  end

  def test_project_without_extra_folders_does_not_warn
    assert_empty warnings_for([])
  end

  def test_default_folders_under_src_do_not_warn
    assert_empty warnings_for(%w[src/models src/endpoints src/operations src/schemas])
  end

  def test_extra_folder_under_src_warns_with_its_path
    assert_equal [SRC_UTILS_MESSAGE], warnings_for(%w[src/models src/utils])
  end

  def test_helpers_of_a_web_project_do_not_warn
    assert_empty warnings_for(%w[src/endpoints src/helpers], template: :web)
  end

  def test_helpers_of_a_webapi_project_warn
    assert_equal ["pedidos: src/helpers/ is loaded as Pedidos::Helpers (0.28); add it to paths ignore: if it is not code"],
                 warnings_for(%w[src/endpoints src/helpers])
  end

  private

  # Each folder gets a Ruby file; the ones in empty: stay as the templates leave them, with a .keep only.
  def warnings_for(folders, paths: {}, empty: [], template: :webapi)
    Dir.mktmpdir do |dir|
      folders.each { write_ruby_file(dir, it) }
      empty.each { FileUtils.mkdir_p(File.join(dir, it)) }
      project = Boto::Project.new(name: PROJECT, template:, refs: [], line: 1, paths: paths)
      layout = Boto::ProjectLayout.new(project, dir: dir)

      Boto::CLI::Warnings::LoadedFolders.new(project: project, layout: layout).warnings
    end
  end

  def write_ruby_file(dir, folder)
    FileUtils.mkdir_p(File.join(dir, folder))
    File.write(File.join(dir, folder, "code.rb"), "")
  end
end
