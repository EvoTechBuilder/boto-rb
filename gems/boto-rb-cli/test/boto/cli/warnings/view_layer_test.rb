# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::Warnings::ViewLayerTest < Minitest::Test
  SOURCE = <<~BOTO
    solution "shop"
    project "sales", template: :webapi
    project "storefront", template: :web, refs: %w[sales]
  BOTO

  OPERATION = "class Sales::Products::List < Boto::Operation\nend\n"
  READ_THROUGH_ENDPOINT = "class Storefront::Views::Products::Index < Boto::View\n  call_endpoint Storefront::Products::Index\nend\n"
  READS_OPERATION = <<~RUBY
    class Storefront::Views::Products::Index < Boto::View
      def mount = Sales::Products::List.call
    end
  RUBY

  def test_a_view_that_reaches_a_ref_operation_fails_with_its_file_and_line
    warnings = warnings_for("apps/sales/src/operations/products/list.rb" => OPERATION,
                            "apps/storefront/src/views/products/index.rb" => READS_OPERATION)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "storefront: src/views/products/index.rb:2 uses Sales::Products::List"
    assert_includes warnings.first, "call_endpoint"
  end

  def test_a_view_that_reads_through_its_endpoint_is_not_pointed_out
    warnings = warnings_for("apps/sales/src/operations/products/list.rb" => OPERATION,
                            "apps/storefront/src/views/products/index.rb" => READ_THROUGH_ENDPOINT)

    assert_empty warnings
  end

  def test_a_component_that_reaches_a_ref_model_is_pointed_out_once_per_use
    component = "class Storefront::Components::Cart < Boto::Component\n  def a = Sales::Order.new\n" \
                "  def b = Sales::Order.new\nend\n"
    warnings = warnings_for("apps/storefront/src/components/cart.rb" => component,
                            "apps/sales/src/models/order.rb" => "class Sales::Order < Boto::Model\nend\n")

    assert_equal 2, warnings.size
    assert_includes warnings.last, "storefront: src/components/cart.rb:3 uses Sales::Order"
  end

  def test_a_project_reaching_its_own_repository_is_pointed_out
    warnings = warnings_for("apps/storefront/src/repositories/products.rb" => "class Storefront::Products < Boto::Repository\nend\n",
                            "apps/storefront/src/views/products/index.rb" => "class Storefront::Views::Products::Index < Boto::View\n  Storefront::Products.all\nend\n")

    assert_equal 1, warnings.size
    assert_includes warnings.first, "storefront: src/views/products/index.rb:2 uses Storefront::Products"
  end

  private

  def warnings_for(files)
    Dir.mktmpdir do |root|
      files.each { |relative, body| write(root, relative, body) }
      plan = Boto::Botofile.parse(SOURCE)
      Boto::CLI::Warnings::ViewLayer.for_projects(plan.projects, plan: plan, root: root)
    end
  end

  def write(root, relative, body)
    path = File.join(root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end
end
