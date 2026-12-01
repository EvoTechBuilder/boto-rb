# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

class Boto::ProjectLayoutTest < Minitest::Test
  def project(paths: {})
    Boto::Project.new(name: "pedidos", template: :webapi, refs: [], line: 1, paths: paths)
  end

  def with_project_dir(*folders)
    Dir.mktmpdir do |dir|
      folders.each { |folder| FileUtils.mkdir_p(File.join(dir, folder)) }
      yield dir
    end
  end

  def test_folder_defaults_to_the_default_path
    layout = Boto::ProjectLayout.new(project, dir: "/unused")

    assert_equal "models", layout.folder(:models)
    assert_equal "db/migrations", layout.folder(:migrations)
  end

  def test_folder_uses_declared_path
    layout = Boto::ProjectLayout.new(project(paths: { models: "domain/models" }), dir: "/unused")

    assert_equal "domain/models", layout.folder(:models)
    assert_equal "schemas", layout.folder(:schemas)
  end

  def test_a_migrations_folder_outside_db_is_ignored_as_code
    layout = Boto::ProjectLayout.new(project(paths: { migrations: "infra/db/migrations" }), dir: "/app")

    assert_includes layout.ignored, "/app/infra/db/migrations"
  end

  def test_roots_list_existing_code_folders_as_absolute_paths
    with_project_dir("endpoints", "models", "db/migrations") do |dir|
      layout = Boto::ProjectLayout.new(project, dir: dir)

      assert_equal [File.join(dir, "endpoints"), File.join(dir, "models")], layout.roots
    end
  end

  def test_roots_leave_out_migrations
    with_project_dir("db/migrations") do |dir|
      assert_empty Boto::ProjectLayout.new(project, dir: dir).roots
    end
  end

  def test_declared_folder_replaces_the_default_one_as_root
    with_project_dir("models", "domain/models") do |dir|
      layout = Boto::ProjectLayout.new(project(paths: { models: "domain/models" }), dir: dir)

      assert_equal [File.join(dir, "domain/models")], layout.roots
    end
  end

  def test_ignored_has_reserved_folders_declared_ignore_and_root_ruby_files
    with_project_dir("scripts") do |dir|
      File.write(File.join(dir, "seed.rb"), "")
      layout = Boto::ProjectLayout.new(project(paths: { ignore: %w[scripts] }), dir: dir)

      assert_includes layout.ignored, File.join(dir, "config")
      assert_includes layout.ignored, File.join(dir, "db")
      assert_includes layout.ignored, File.join(dir, "scripts")
      assert_includes layout.ignored, File.join(dir, "seed.rb")
    end
  end

  def test_source_dirs_list_top_level_folders_without_reserved_ignored_or_hidden
    with_project_dir("endpoints", "utils", "domain/models", "config", "scripts", "legacy", ".git") do |dir|
      layout = Boto::ProjectLayout.new(project(paths: { ignore: %w[legacy] }), dir: dir)

      assert_equal %w[domain endpoints utils], layout.source_dirs
    end
  end

  def test_source_dirs_are_empty_when_project_dir_is_missing
    assert_empty Boto::ProjectLayout.new(project, dir: "/nonexistent/pedidos").source_dirs
  end
end
