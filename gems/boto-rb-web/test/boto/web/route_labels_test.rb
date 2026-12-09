# frozen_string_literal: true

require "test_helper"

class Boto::Web::RouteLabelsTest < Minitest::Test
  module Storefront
    module Components
      class BuyButton < Boto::Component
        selector "boto-buy-button"

        action def buy
        end
      end
    end

    module Products
      class Index < Boto::Endpoint
        get "/products"
      end
    end

    module Views
      module Products
        class Index < Boto::View
          action def add
          end
        end
      end
    end
  end

  # Every class has a template: this file stands in for it.
  FOUND = Struct.new(:path) do
    def template(_klass) = path
  end.new(__FILE__)

  PAGE = Storefront::Views::Products::Index
  BUTTON = Storefront::Components::BuyButton

  def labels
    registry = Boto::Web::Registry.new(views: [PAGE], components: [BUTTON], locator: FOUND)
    Boto::Web::RouteLabels.new(registry:, namespace: Storefront)
  end

  def test_a_page_labels_its_actions_and_its_protocol_kinds
    assert_equal "/_boto/web/views/products/index#add", labels.for(PAGE, "add")
    assert_equal "/_boto/web/views/products/index#refresh", labels.for(PAGE, :refresh)
    assert_equal "/_boto/web/views/products/index#block", labels.for(PAGE, :block)
    assert_equal "/_boto/web/views/products/index#mount", labels.for(PAGE, :mount)
  end

  def test_a_component_leaves_out_the_namespace_and_snake_cases_the_rest
    assert_equal "/_boto/web/components/buy_button#buy", labels.for(BUTTON, "buy")
    assert_equal "/_boto/web/components/buy_button#refresh", labels.for(BUTTON, :refresh)
  end

  def test_an_unknown_class_or_name_has_no_label
    assert_nil labels.for(Object, "add")
    assert_nil labels.for(PAGE, "buy")
    assert_nil labels.for(PAGE, "mount")
    assert_nil labels.for(BUTTON, "nope")
  end

  def test_each_route_lists_the_labels_of_every_class
    routes = []
    labels.each_route { routes << _1 }

    assert_equal 8, routes.size
    assert_includes routes, "/_boto/web/components/buy_button#mount"
    assert_includes routes, "/_boto/web/views/products/index#add"
  end

  def test_the_labels_are_frozen
    assert_predicate labels.for(PAGE, "add"), :frozen?
    assert_predicate labels.for(BUTTON, :block), :frozen?
    labels.each_route { assert_predicate _1, :frozen? }
  end

  def test_a_project_without_views_has_no_labels
    assert_nil Boto::Web::RouteLabels::NONE.for(PAGE, :refresh)
    routes = []
    Boto::Web::RouteLabels::NONE.each_route { routes << _1 }
    assert_empty routes
  end
end
