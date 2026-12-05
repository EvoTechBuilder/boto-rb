# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::ProjectLoaderViewsTest < Minitest::Test
  PAINEL = 'project "painel", template: :webapi'
  PAINEL_UI = 'project "painel", template: :webapi, paths: { components: "ui" }'
  CART = "class Painel::Components::Cart\n  def self.ok = true\nend\n"

  def teardown
    @loader&.unload
  end

  def test_components_folder_loads_under_the_project_components_namespace
    Dir.mktmpdir do |root|
      write_file(root, "apps/painel/src/components/cart.rb", CART)
      @loader = load_project(root)

      assert Painel::Components::Cart.ok
    end
  end

  def test_flat_components_folder_loads_under_the_project_components_namespace
    Dir.mktmpdir do |root|
      write_file(root, "apps/painel/components/cart.rb", CART)
      @loader = load_project(root)

      assert Painel::Components::Cart.ok
    end
  end

  def test_declared_components_folder_loads_under_the_project_components_namespace
    Dir.mktmpdir do |root|
      write_file(root, "apps/painel/ui/cart.rb", CART)
      @loader = load_project(root, PAINEL_UI)

      assert Painel::Components::Cart.ok
    end
  end

  def test_ruby_files_in_views_are_not_loaded
    Dir.mktmpdir do |root|
      write_file(root, "apps/painel/src/views/orders/show.rb", "class Painel::Orders::Show\nend\n")
      write_file(root, "apps/painel/src/views/_components/cart.rb", "class Painel::Components::Cart\nend\n")
      @loader = load_project(root)

      refute defined?(Painel::Orders::Show)
      refute defined?(Painel::Components::Cart)
    end
  end

  def test_templates_in_views_do_not_break_the_boot
    Dir.mktmpdir do |root|
      write_file(root, "apps/painel/src/views/_layouts/application.html.erb", "<html></html>\n")
      write_file(root, "apps/painel/src/views/orders/index.html.erb", "<ul></ul>\n")
      write_file(root, "apps/painel/src/components/cart.rb", CART)
      @loader = load_project(root)

      assert Painel::Components::Cart.ok
    end
  end

  private

  def write_file(root, relative, body)
    path = File.join(root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end

  def load_project(root, declaration = PAINEL)
    project = Boto::Botofile.parse(%(solution "shop"\n#{declaration}\n)).project("painel")
    Boto::ProjectLoader.new(project, root: root).setup
  end
end
