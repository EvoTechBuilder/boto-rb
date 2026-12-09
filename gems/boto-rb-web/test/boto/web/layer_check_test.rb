# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

# The boot check of a view's layer: a view or a component must not reach the operations of its project or refs.
class Boto::Web::LayerCheckTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-layer-check"
  ENV_HASH = { "BOTO_SECRET_KEY" => SECRET }.freeze
  PROJECT = "shop"
  NAMESPACE = "Shop"
  OPERATION = "src/operations/products/list.rb"
  COMPONENT = "src/components/shop/list_card.rb"

  def test_a_component_that_calls_an_operation_fails_the_boot_in_test
    source = "class Shop::Components::ListCard\n  def render = Shop::Products::List.call\nend\n"
    with_project(COMPONENT => source) do |dir|
      error = assert_raises(Boto::View::LayerError) { build(dir, env_name: "test") }

      assert_equal "#{COMPONENT}:2 uses Shop::Products::List; read it through the endpoint (call_endpoint or source)",
                   error.message
    end
  end

  def test_the_check_runs_in_development_too
    with_project(COMPONENT => "x = Shop::Products::List\n") do |dir|
      assert_raises(Boto::View::LayerError) { build(dir, env_name: "development") }
    end
  end

  def test_production_does_not_run_the_check
    with_project(COMPONENT => "x = Shop::Products::List\n") do |dir|
      assert_instance_of Boto::App, build(dir, env_name: "production")
    end
  end

  def test_a_clean_view_boots
    source = "class Shop::Components::ListCard\n  def render = call_endpoint(Shop::Products::Index)\nend\n"
    with_project(COMPONENT => source) do |dir|
      assert_instance_of Boto::App, build(dir, env_name: "test")
    end
  end

  private

  def with_project(files)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "src/views/shop"))
      files.merge(OPERATION => "").each { |relative, body| write(dir, relative, body) }
      yield dir
    end
  end

  def write(dir, relative, body)
    path = File.join(dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end

  def build(dir, env_name:)
    project = Boto::Project.new(name: PROJECT, template: :web, refs: [], line: 1)
    layout = Boto::ProjectLayout.new(project, dir: dir)
    owners = [Boto::ViewLayer::Owner.new(namespace: NAMESPACE, layer: Boto::ViewLayer.new(layout, dir: dir))]
    Boto::App.new(namespace: Module.new, env_name: env_name, env: ENV_HASH, error_output: StringIO.new,
                  extensions: [Boto::Web::AppExtension.new], extension_options: { web: {} },
                  project_layout: layout, view_layers: owners)
  end
end
