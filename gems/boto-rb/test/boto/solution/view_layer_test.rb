# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::ViewLayerTest < Minitest::Test
  Violation = Boto::ViewLayer::Violation
  PROJECT = "storefront"

  def test_layer_constants_follow_the_loader_names
    files = {
      "src/operations/products/list.rb" => "",
      "src/repositories/order_items.rb" => "",
      "src/models/order.rb" => ""
    }
    with_layer(files) do |layer|
      assert_equal %w[Sales::Order Sales::OrderItems Sales::Products::List], layer.layer_constants("Sales").sort
    end
  end

  def test_a_view_that_calls_an_operation_is_a_violation_with_its_line
    files = { "src/views/products/index.rb" => "class X < Boto::View\n  def mount = Sales::Products::List.call\nend\n" }
    with_layer(files) do |layer|
      assert_equal [Violation.new(path: "src/views/products/index.rb", line: 2, constant: "Sales::Products::List")],
                   layer.violations(%w[Sales::Products::List])
    end
  end

  def test_a_constant_under_a_forbidden_name_is_a_violation
    files = { "src/components/cart.rb" => "class C < Boto::Component\n  x = Sales::Order::Status\nend\n" }
    with_layer(files) do |layer|
      assert_equal [Violation.new(path: "src/components/cart.rb", line: 2, constant: "Sales::Order::Status")],
                   layer.violations(%w[Sales::Order])
    end
  end

  def test_a_relative_name_inside_the_project_module_is_a_violation
    source = "module Storefront\n  class X < Boto::View\n    def a = Orders::Change.call\n  end\nend\n"
    with_layer({ "src/views/orders/index.rb" => source }) do |layer|
      assert_equal [Violation.new(path: "src/views/orders/index.rb", line: 3, constant: "Orders::Change")],
                   layer.violations(%w[Storefront::Orders::Change])
    end
  end

  def test_a_view_that_calls_its_endpoint_is_not_a_violation
    files = { "src/views/products/index.rb" => "class X < Boto::View\n  call_endpoint Storefront::Products::Index\nend\n" }
    with_layer(files) { |layer| assert_empty layer.violations(%w[Sales::Products::List]) }
  end

  def test_a_name_that_only_shares_a_prefix_is_not_a_violation
    files = { "src/views/products/index.rb" => "x = Sales::ProductsList\n" }
    with_layer(files) { |layer| assert_empty layer.violations(%w[Sales::Products]) }
  end

  def test_endpoints_and_operations_are_not_scanned
    files = { "src/endpoints/products/index.rb" => "Sales::Products::List.call\n",
              "src/operations/checkout.rb" => "Sales::Products::List.call\n" }
    with_layer(files) { |layer| assert_empty layer.violations(%w[Sales::Products::List]) }
  end

  def test_a_file_that_does_not_parse_is_left_to_the_boot
    files = { "src/views/broken.rb" => "class X <\n" }
    with_layer(files) { |layer| assert_empty layer.violations(%w[Sales::Products::List]) }
  end

  def test_a_missing_folder_has_no_files
    with_layer({}) { |layer| assert_empty layer.layer_constants("Sales") }
  end

  def test_owners_are_the_project_then_its_refs
    solution = Struct.new(:projects) { def project(name) = projects.fetch(name) }
    library = Boto::Project.new(name: "sales", template: :library, refs: [], line: 1)
    shop = Boto::Project.new(name: PROJECT, template: :web, refs: %w[sales], line: 2)
    owners = Boto::ViewLayer.owners(shop, solution: solution.new({ "sales" => library }), root: "/loja")

    assert_equal %w[Storefront Sales], owners.map(&:namespace)
    assert_instance_of Boto::ViewLayer, owners.last.layer
  end

  private

  def with_layer(files)
    Dir.mktmpdir do |dir|
      files.each { |relative, body| write(dir, relative, body) }
      project = Boto::Project.new(name: PROJECT, template: :web, refs: [], line: 1, paths: {})
      layout = Boto::ProjectLayout.new(project, dir: dir)
      yield Boto::ViewLayer.new(layout, dir: dir)
    end
  end

  def write(dir, relative, body)
    path = File.join(dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end
end
