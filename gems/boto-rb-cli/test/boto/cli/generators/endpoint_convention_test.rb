# frozen_string_literal: true

require "test_helper"

class Boto::CLI::EndpointConventionTest < Minitest::Test
  Convention = Boto::CLI::Generators::EndpointConvention
  Rule = Convention::Rule

  EXPECTED_RULES = {
    "index" => Rule.new(verb: "get", path: "/products", body: nil, returns: "[product]", api_version: nil),
    "show" => Rule.new(verb: "get", path: "/products/:id", body: nil, returns: "product", api_version: nil),
    "create" => Rule.new(verb: "post", path: "/products", body: "product_input", returns: "product", api_version: nil),
    "update" => Rule.new(verb: "patch", path: "/products/:id", body: "product_input", returns: "product",
                         api_version: nil),
    "destroy" => Rule.new(verb: "delete", path: "/products/:id", body: nil, returns: nil, api_version: nil),
    "search" => Rule.new(verb: "query", path: "/products/search", body: "product_filter", returns: "[product]",
                         api_version: nil)
  }.freeze

  def test_derives_rule_for_each_known_action
    EXPECTED_RULES.each do |action, expected|
      assert_equal expected, Convention.for("products/#{action}"), action
    end
  end

  def test_nested_folders_form_the_route_base
    expected = Rule.new(verb: "get", path: "/admin/products/:id", body: nil, returns: "product", api_version: nil)

    assert_equal expected, Convention.for("admin/products/show")
  end

  def test_version_folder_is_left_out_of_the_route
    expected = Rule.new(verb: "get", path: "/products/:id", body: nil, returns: "product", api_version: "v2")

    assert_equal expected, Convention.for("v2/products/show")
  end

  def test_version_folder_keeps_the_resource_and_its_schemas
    expected = Rule.new(verb: "post", path: "/products", body: "product_input", returns: "product", api_version: "v10")

    assert_equal expected, Convention.for("v10/products/create")
  end

  def test_version_folder_keeps_nested_folders_in_the_route
    expected = Rule.new(verb: "get", path: "/admin/products/:id", body: nil, returns: "product", api_version: "v2")

    assert_equal expected, Convention.for("v2/admin/products/show")
  end

  def test_version_folder_without_a_resource_returns_nil
    assert_nil Convention.for("v2/show")
  end

  def test_api_version_is_the_first_folder_when_it_is_a_version
    assert_equal "v2", Convention.api_version("v2/products/show")
    assert_equal "v10", Convention.api_version("v10/show")
  end

  def test_api_version_is_nil_without_a_version_folder
    assert_nil Convention.api_version("products/show")
    assert_nil Convention.api_version("admin/v2/products/show")
    assert_nil Convention.api_version("v2")
  end

  def test_unknown_action_returns_nil
    assert_nil Convention.for("products/publish")
  end

  def test_name_without_folder_returns_nil
    assert_nil Convention.for("show")
  end

  def test_known_actions_are_frozen_in_table_order
    assert_equal %w[index show create update destroy search], Convention::KNOWN_ACTIONS
    assert_predicate Convention::KNOWN_ACTIONS, :frozen?
  end

  def test_singular_of_plural_words
    assert_equal "product", Convention.singular("products")
    assert_equal "category", Convention.singular("categories")
    assert_equal "pedido", Convention.singular("pedidos")
  end

  def test_singular_keeps_words_that_are_not_plural
    assert_equal "address", Convention.singular("address")
    assert_equal "data", Convention.singular("data")
  end

  def test_singular_strips_s_from_status
    assert_equal "statu", Convention.singular("status")
  end
end
