# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::ProjectLoaderViewsTest < Minitest::Test
  PAINEL = 'project "painel", template: :webapi'
  PAINEL_UI = 'project "painel", template: :webapi, paths: { views: "ui" }'

  def teardown
    @loader&.unload
  end

  def test_views_folder_loads_under_the_views_namespace
    Dir.mktmpdir do |root|
      write_file(root, "apps/painel/src/views/orders/show.rb", "class Painel::Views::Orders::Show\n  def self.ok = true\nend\n")
      @loader = load_project(root)

      assert Painel::Views::Orders::Show.ok
    end
  end

  def test_components_folder_loads_under_the_project_components_namespace
    Dir.mktmpdir do |root|
      write_file(root, "apps/painel/src/views/_components/cart.rb", "class Painel::Components::Cart\n  def self.ok = true\nend\n")
      @loader = load_project(root)

      assert Painel::Components::Cart.ok
    end
  end

  def test_components_do_not_collide_with_a_views_folder_of_the_same_name
    Dir.mktmpdir do |root|
      write_file(root, "apps/painel/src/views/components/index.rb", "class Painel::Views::Components::Index\n  def self.ok = true\nend\n")
      write_file(root, "apps/painel/src/views/_components/cart.rb", "class Painel::Components::Cart\n  def self.ok = true\nend\n")
      @loader = load_project(root)

      assert Painel::Views::Components::Index.ok
      assert Painel::Components::Cart.ok
    end
  end

  def test_declared_views_folder_loads_under_the_views_namespace
    Dir.mktmpdir do |root|
      write_file(root, "apps/painel/ui/orders/show.rb", "class Painel::Views::Orders::Show\n  def self.ok = true\nend\n")
      @loader = load_project(root, PAINEL_UI)

      assert Painel::Views::Orders::Show.ok
    end
  end

  def test_flat_layout_loads_views_folder_under_the_views_namespace
    Dir.mktmpdir do |root|
      write_file(root, "apps/painel/views/orders/show.rb", "class Painel::Views::Orders::Show\n  def self.ok = true\nend\n")
      @loader = load_project(root)

      assert Painel::Views::Orders::Show.ok
    end
  end

  def test_private_views_folders_other_than_components_are_not_loaded
    Dir.mktmpdir do |root|
      write_file(root, "apps/painel/src/views/_layouts/application.html.erb", "<html></html>\n")
      @loader = load_project(root)

      refute Painel::Views.const_defined?(:Layouts, false)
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
