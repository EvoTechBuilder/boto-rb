# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::LoadedFoldersNoticeTest < Minitest::Test
  PROJECT = "pedidos"
  UTILS_MESSAGE = "pedidos: utils/ is loaded as Pedidos::Utils (0.28); add it to paths ignore: if it is not code"

  def test_unlisted_top_level_folder_warns
    assert_equal [UTILS_MESSAGE], warnings_for(%w[endpoints utils])
  end

  def test_default_folders_do_not_warn
    assert_empty warnings_for(%w[endpoints models operations schemas middlewares repositories])
  end

  def test_reserved_folders_do_not_warn
    assert_empty warnings_for(%w[config test bin scripts db])
  end

  def test_declared_folder_and_its_parent_do_not_warn
    assert_empty warnings_for(%w[domain], paths: { models: "domain/models" })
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

  private

  def warnings_for(folders, paths: {})
    Dir.mktmpdir do |dir|
      folders.each { FileUtils.mkdir_p(File.join(dir, _1)) }
      project = Boto::Project.new(name: PROJECT, template: :webapi, refs: [], line: 1, paths: paths)
      layout = Boto::ProjectLayout.new(project, dir: dir)

      Boto::CLI::LoadedFoldersNotice.new(project: project, layout: layout).warnings
    end
  end
end
