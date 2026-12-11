# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

class Boto::ProjectLayoutTest < Minitest::Test
  def project(paths: {}, template: :webapi)
    Boto::Project.new(name: "pedidos", template: template, refs: [], line: 1, paths: paths)
  end

  def layout_for(dir, paths: {}, template: :webapi)
    Boto::ProjectLayout.new(project(paths: paths, template: template), dir: dir)
  end

  def with_project_dir(*folders)
    Dir.mktmpdir do |dir|
      folders.each { |folder| FileUtils.mkdir_p(File.join(dir, folder)) }
      yield dir
    end
  end

  def write_file(dir, relative, content = "")
    FileUtils.mkdir_p(File.dirname(File.join(dir, relative)))
    File.write(File.join(dir, relative), content)
  end

  def test_bundle_group_is_the_project_group
    assert_equal :boto_project_pedidos, Boto::ProjectLayout.new(project, dir: "/unused").bundle_group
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

  def test_plain_layout_keeps_test_folder_equal_to_folder
    layout = layout_for("/unused")

    assert_equal "models", layout.test_folder(:models)
    assert_equal layout.folder(:models), layout.test_folder(:models)
  end

  def test_src_layout_puts_default_folders_under_src
    with_project_dir("src") do |dir|
      layout = layout_for(dir)

      assert_predicate layout, :src?
      assert_equal "src/models", layout.folder(:models)
      assert_equal "db/migrations", layout.folder(:migrations)
      assert_equal File.join(dir, "src"), layout.source_root
    end
  end

  def test_declared_path_wins_over_the_src_default
    with_project_dir("src") do |dir|
      layout = layout_for(dir, paths: { models: "src/domain/models" })

      assert_equal "src/domain/models", layout.folder(:models)
    end
  end

  def test_src_layout_test_folder_drops_the_src_prefix
    with_project_dir("src") do |dir|
      layout = layout_for(dir)

      assert_equal "models", layout.test_folder(:models)
      assert_equal "db/migrations", layout.test_folder(:migrations)
    end
  end

  def test_plain_layout_source_root_is_the_project_dir
    with_project_dir("endpoints") do |dir|
      layout = layout_for(dir)

      refute_predicate layout, :src?
      assert_equal dir, layout.source_root
    end
  end

  def test_src_layout_lists_source_dirs_relative_to_the_project
    with_project_dir("src/endpoints", "src/utils", "src/legacy", "src/.git", "config") do |dir|
      layout = layout_for(dir, paths: { ignore: %w[src/legacy] })

      assert_equal %w[src/endpoints src/utils], layout.source_dirs
    end
  end

  def test_src_layout_ignores_ruby_files_at_the_root_of_src
    with_project_dir("src") do |dir|
      write_file(dir, "src/seed.rb")
      layout = layout_for(dir)

      assert_includes layout.ignored, File.join(dir, "src", "seed.rb")
    end
  end

  def test_frontend_template_with_src_stays_plain
    with_project_dir("src") do |dir|
      layout = layout_for(dir, template: :spa)

      refute_predicate layout, :src?
      assert_equal "models", layout.folder(:models)
      assert_equal dir, layout.source_root
    end
  end

  def test_mixed_folders_is_empty_in_the_plain_layout
    with_project_dir("endpoints") do |dir|
      write_file(dir, "endpoints/index.rb")

      assert_empty layout_for(dir).mixed_folders
    end
  end

  def test_mixed_folders_lists_top_code_folders_with_ruby_files
    with_project_dir("src", "models") do |dir|
      write_file(dir, "endpoints/x/index.rb")
      write_file(dir, "models/.keep")
      layout = layout_for(dir)

      assert_equal %w[endpoints], layout.mixed_folders
    end
  end

  def test_mixed_folders_lists_a_top_views_folder_with_ruby_files
    with_project_dir("src") do |dir|
      write_file(dir, "views/home/index.rb")
      write_file(dir, "views/home/show.html.erb")

      assert_equal %w[views], layout_for(dir).mixed_folders
    end
  end

  def test_layouts_root_is_the_private_layouts_folder_of_the_views
    layout = layout_for("/app/pedidos", paths: { views: "ui/views" })

    assert_equal "/app/pedidos/ui/views/_layouts", layout.layouts_root
  end

  def test_assets_root_is_under_src_when_the_project_has_one
    with_project_dir("src") do |dir|
      assert_equal File.join(dir, "src/assets"), layout_for(dir).assets_root
    end
  end

  def test_assets_root_is_at_the_project_root_without_src
    with_project_dir do |dir|
      assert_equal File.join(dir, "assets"), layout_for(dir).assets_root
    end
  end

  def test_tmp_root_is_the_project_tmp_folder
    assert_equal "/app/pedidos/tmp", layout_for("/app/pedidos").tmp_root
  end

  def test_components_is_a_code_folder_of_its_own
    with_project_dir("components", "views") do |dir|
      layout = layout_for(dir)

      assert_equal "components", layout.folder(:components)
      assert_equal File.join(dir, "components"), layout.components_root
      assert_equal [File.join(dir, "components"), File.join(dir, "views")], layout.roots
    end
  end

  def test_src_layout_puts_components_under_src
    with_project_dir("src") do |dir|
      assert_equal "src/components", layout_for(dir).folder(:components)
    end
  end

  def test_views_folder_is_a_root_of_its_own_and_not_ignored
    with_project_dir("views") do |dir|
      layout = layout_for(dir)

      assert_includes layout.roots, File.join(dir, "views")
      refute_includes layout.ignored, File.join(dir, "views")
    end
  end

  def test_src_views_folder_is_a_root_left_out_of_source_dirs
    with_project_dir("src/views", "src/endpoints") do |dir|
      layout = layout_for(dir)

      assert_includes layout.roots, File.join(dir, "src", "views")
      assert_equal %w[src/endpoints], layout.source_dirs
      assert_equal %w[src/endpoints src/views], layout.code_dirs
    end
  end

  def test_views_templates_folders_are_ignored
    with_project_dir("src/views") do |dir|
      layout = layout_for(dir)

      assert_includes layout.ignored, File.join(dir, "src", "views", "_layouts")
      assert_includes layout.ignored, File.join(dir, "src", "views", "_components")
    end
  end

  def test_template_path_for_a_view_class_is_the_template_beside_it
    with_project_dir("src/views") do |dir|
      layout = layout_for(dir)

      assert_equal File.join(dir, "src/views/products/index.html.erb"),
                   layout.template_path_for(File.join(dir, "src/views/products/index.rb"))
    end
  end

  def test_template_path_for_keeps_the_endpoint_and_component_mappings
    with_project_dir("src/endpoints", "src/components") do |dir|
      layout = layout_for(dir)

      assert_equal File.join(dir, "src/views/orders/show.html.erb"),
                   layout.template_path_for(File.join(dir, "src/endpoints/orders/show.rb"))
      assert_equal File.join(dir, "src/views/_components/cart.html.erb"),
                   layout.template_path_for(File.join(dir, "src/components/cart.rb"))
    end
  end

  def test_view_and_endpoint_mirror_each_other_under_src
    with_project_dir("src/endpoints", "src/views") do |dir|
      layout = layout_for(dir)
      endpoint = File.join(dir, "src/endpoints/orders/show.rb")
      view = File.join(dir, "src/views/orders/show.rb")

      assert_equal view, layout.view_for_endpoint(endpoint)
      assert_equal endpoint, layout.endpoint_for_view(view)
    end
  end

  def test_view_and_endpoint_mirror_each_other_in_the_flat_layout
    with_project_dir("endpoints", "views") do |dir|
      layout = layout_for(dir)

      assert_equal File.join(dir, "views/orders/show.rb"),
                   layout.view_for_endpoint(File.join(dir, "endpoints/orders/show.rb"))
      assert_equal File.join(dir, "endpoints/orders/show.rb"),
                   layout.endpoint_for_view(File.join(dir, "views/orders/show.rb"))
    end
  end

  def test_mirror_is_nil_outside_the_mirrored_folders
    with_project_dir("endpoints", "views") do |dir|
      layout = layout_for(dir)

      assert_nil layout.view_for_endpoint(File.join(dir, "operations/x.rb"))
      assert_nil layout.endpoint_for_view(File.join(dir, "views/_layouts/x.rb"))
    end
  end

  def test_template_path_for_an_endpoint_mirrors_it_under_views
    with_project_dir("endpoints") do |dir|
      layout = layout_for(dir)

      assert_equal File.join(dir, "views/orders/index.html.erb"),
                   layout.template_path_for(File.join(dir, "endpoints/orders/index.rb"))
    end
  end

  def test_template_path_for_an_endpoint_in_the_src_layout
    with_project_dir("src") do |dir|
      layout = layout_for(dir)

      assert_equal File.join(dir, "src/views/orders/index.html.erb"),
                   layout.template_path_for(File.join(dir, "src/endpoints/orders/index.rb"))
    end
  end

  def test_template_path_for_an_endpoint_with_a_declared_folder
    layout = layout_for("/app/pedidos", paths: { endpoints: "http/endpoints" })

    assert_equal "/app/pedidos/views/a/b.html.erb",
                 layout.template_path_for("/app/pedidos/http/endpoints/a/b.rb")
  end

  def test_template_path_for_a_component_goes_to_views_components
    with_project_dir("src") do |dir|
      layout = layout_for(dir)

      assert_equal File.join(dir, "src/views/_components/cart.html.erb"),
                   layout.template_path_for(File.join(dir, "src/components/cart.rb"))
    end
  end

  def test_template_path_for_a_file_outside_endpoints_and_components_is_nil
    layout = layout_for("/app/pedidos")

    assert_nil layout.template_path_for("/app/pedidos/models/order.rb")
    assert_nil layout.template_path_for("/app/pedidos/endpoints2/index.rb")
  end
end
