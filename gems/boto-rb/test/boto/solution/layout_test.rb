# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::LayoutTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir("boto-layout")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def project(name, template: :webapi)
    Boto::Project.new(name: name, template: template, refs: [], line: 1)
  end

  def solution(*projects)
    Boto::Solution.new(name: "loja", projects: projects)
  end

  def make_dir(*parts)
    FileUtils.mkdir_p(File.join(@root, *parts))
  end

  def write_file(*parts)
    path = File.join(@root, *parts)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "")
  end

  def test_passes_without_legacy_directories
    make_dir("apps", "pedidos")

    assert_nil Boto::Layout.check!(solution(project("pedidos")), root: @root)
  end

  def test_raises_when_http_project_is_still_in_services
    make_dir("services", "pedidos")

    error = assert_raises(Boto::LegacyLayoutError) do
      Boto::Layout.check!(solution(project("pedidos")), root: @root)
    end

    assert_equal <<~MESSAGE.chomp, error.message
      project "pedidos" is in services/pedidos; HTTP projects now live in apps/pedidos.
      Fix: git mv services/pedidos apps/pedidos
    MESSAGE
  end

  def test_raises_one_block_per_legacy_project
    make_dir("services", "pedidos")
    make_dir("services", "api")

    error = assert_raises(Boto::LegacyLayoutError) do
      Boto::Layout.check!(solution(project("pedidos"), project("api", template: :microservice)), root: @root)
    end

    assert_equal %w[pedidos api], error.projects
    assert_equal <<~MESSAGE.chomp, error.message
      project "pedidos" is in services/pedidos; HTTP projects now live in apps/pedidos.
      Fix: git mv services/pedidos apps/pedidos
      project "api" is in services/api; HTTP projects now live in apps/api.
      Fix: git mv services/api apps/api
    MESSAGE
  end

  def test_passes_when_both_directories_exist
    make_dir("services", "pedidos")
    make_dir("apps", "pedidos")

    assert_nil Boto::Layout.check!(solution(project("pedidos")), root: @root)
  end

  def test_library_in_libs_is_never_legacy
    make_dir("libs", "dominio")
    make_dir("services", "dominio")

    assert_nil Boto::Layout.check!(solution(project("dominio", template: :library)), root: @root)
  end

  def test_passes_with_a_clean_src_layout
    make_dir("apps", "pedidos", "src", "models")

    assert_nil Boto::Layout.check!(solution(project("pedidos")), root: @root)
  end

  def test_raises_when_src_project_keeps_code_outside_it
    make_dir("apps", "vendas", "src")
    write_file("apps", "vendas", "endpoints", "index.rb")
    write_file("apps", "vendas", "models", "order.rb")

    error = assert_raises(Boto::MixedLayoutError) do
      Boto::Layout.check!(solution(project("vendas")), root: @root)
    end

    assert_equal ["vendas"], error.projects
    assert_equal <<~MESSAGE.chomp, error.message
      project "vendas" has src/ and code outside it (endpoints, models): move these folders into apps/vendas/src/
    MESSAGE
  end

  def test_raises_with_a_git_mv_per_ruby_file_in_views
    write_file("apps", "painel", "src", "views", "orders", "index.rb")
    write_file("apps", "painel", "src", "views", "_components", "cart.rb")

    error = assert_raises(Boto::ViewsLayoutError) do
      Boto::Layout.check!(solution(project("painel")), root: @root)
    end

    assert_equal ["painel"], error.projects
    assert_equal <<~MESSAGE.chomp, error.message
      project "painel": views/ holds only templates (.html.erb and .css); move the Ruby files:
        git mv apps/painel/src/views/_components/cart.rb apps/painel/src/components/cart.rb
        git mv apps/painel/src/views/orders/index.rb apps/painel/src/endpoints/orders/index.rb
    MESSAGE
  end

  def test_views_folder_moves_to_the_declared_endpoints_and_components_folders
    write_file("apps", "painel", "views", "index.rb")
    write_file("apps", "painel", "views", "_components", "cart.rb")
    project = Boto::Project.new(name: "painel", template: :webapi, refs: [], line: 1,
                                paths: { endpoints: "http/endpoints", components: "ui" })

    error = assert_raises(Boto::ViewsLayoutError) { Boto::Layout.check!(solution(project), root: @root) }

    assert_includes error.message, "  git mv apps/painel/views/index.rb apps/painel/http/endpoints/index.rb"
    assert_includes error.message, "  git mv apps/painel/views/_components/cart.rb apps/painel/ui/cart.rb"
  end

  def test_views_folder_with_only_templates_passes
    write_file("apps", "painel", "src", "views", "_layouts", "application.html.erb")
    write_file("apps", "painel", "src", "views", "orders", "index.html.erb")
    write_file("apps", "painel", "src", "views", "orders", "index.css")

    assert_nil Boto::Layout.check!(solution(project("painel")), root: @root)
  end

  def test_components_folder_with_ruby_files_passes
    write_file("apps", "painel", "src", "components", "cart.rb")

    assert_nil Boto::Layout.check!(solution(project("painel")), root: @root)
  end
end
