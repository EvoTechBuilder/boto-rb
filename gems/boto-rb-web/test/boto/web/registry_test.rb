# frozen_string_literal: true

require "test_helper"

class RegistryTest < Minitest::Test
  module Painel
    module Components
      class Cart < Boto::Component
        selector "boto-cart"
        input :customer_id, Integer
      end

      class Badge < Boto::Component
        selector "boto-badge"
      end
    end

    module Orders
      class Show < Boto::PageEndpoint
        get "/orders/:id"
        param :id, Integer
      end
    end
  end

  module Versioned
    module V2
      class Home < Boto::PageEndpoint
        get "/"
      end
    end
  end

  # Every class has a template: this file stands in for it.
  FOUND = Struct.new(:path) do
    def template(_klass) = path
  end.new(__FILE__)
  MISSING = Struct.new(:path) do
    def template(_klass) = path
  end.new("/missing/orders/show.html.erb")

  class DuplicateCart < Boto::Component
    selector "boto-cart"
  end

  class RoutedCart < Boto::PageEndpoint
    selector "boto-routed"
    get "/routed"
  end

  class UnselectedCart < Boto::Component
  end

  def test_component_for_finds_a_component_by_selector
    registry = Boto::Web::Registry.new(components: [Painel::Components::Cart, Painel::Components::Badge])

    assert_equal Painel::Components::Cart, registry.component_for("boto-cart")
    assert_nil registry.component_for("boto-missing")
  end

  def test_views_lists_the_pages
    registry = Boto::Web::Registry.new(views: [Painel::Orders::Show], locator: FOUND)

    assert_equal [Painel::Orders::Show], registry.views
    assert_empty registry.components
  end

  def test_from_namespace_collects_components_and_views
    registry = Boto::Web::Registry.from_namespace(Painel, locator: FOUND)

    assert_equal [Painel::Components::Badge, Painel::Components::Cart], registry.components.sort_by(&:name)
    assert_equal [Painel::Orders::Show], registry.views
    assert_equal Painel::Components::Cart, registry.component_for("boto-cart")
  end

  # An endpoint view mirrors the endpoint of the same name, one folder up in the namespace.
  module Store
    module Products
      class Index < Boto::Endpoint
        get "/products"
      end
    end

    module Views
      module Products
        class Index < Boto::View
        end
      end
    end
  end

  module Orphans
    module Views
      module Shelf
        class Index < Boto::View
        end
      end
    end
  end

  def test_from_namespace_attaches_each_endpoint_view_to_its_endpoint
    registry = Boto::Web::Registry.from_namespace(Store, locator: FOUND)

    assert_equal [Store::Views::Products::Index], registry.endpoint_views
    assert_equal [Store::Views::Products::Index], registry.views
    assert_empty registry.pages
    assert_equal Store::Products::Index, Store::Views::Products::Index.endpoint
  end

  def test_pages_and_endpoint_views_split_the_views_by_their_class
    registry = Boto::Web::Registry.new(views: [Painel::Orders::Show, Store::Views::Products::Index], locator: FOUND)

    assert_equal [Painel::Orders::Show], registry.pages
    assert_equal [Store::Views::Products::Index], registry.endpoint_views
  end

  def test_refuses_an_endpoint_view_without_the_endpoint_it_mirrors
    error = assert_raises(Boto::Web::RegistryError) { Boto::Web::Registry.from_namespace(Orphans, locator: FOUND) }

    assert_equal "RegistryTest::Orphans::Views::Shelf::Index has no endpoint: RegistryTest::Orphans::Shelf::Index " \
                 "(the endpoint it mirrors, a Boto::Endpoint)", error.message
  end

  def test_refuses_an_endpoint_view_without_its_template
    error = assert_raises(Boto::Web::RegistryError) do
      Boto::Web::Registry.new(views: [Store::Views::Products::Index], locator: MISSING)
    end

    assert_includes error.message, "RegistryTest::Store::Views::Products::Index has no template"
  end

  def test_from_namespace_without_folders_is_empty
    registry = Boto::Web::Registry.from_namespace(Module.new)

    assert_empty registry.components
    assert_empty registry.views
  end

  def test_refuses_a_selector_used_twice_with_both_classes
    error = assert_raises(Boto::Web::RegistryError) do
      Boto::Web::Registry.new(components: [Painel::Components::Cart, DuplicateCart])
    end

    assert_includes error.message, "boto-cart"
    assert_includes error.message, "RegistryTest::DuplicateCart (#{__FILE__})"
    assert_includes error.message, "RegistryTest::Painel::Components::Cart (#{__FILE__})"
  end

  def test_refuses_a_component_with_a_route
    error = assert_raises(Boto::Web::RegistryError) { Boto::Web::Registry.new(components: [RoutedCart]) }

    assert_includes error.message, "RegistryTest::RoutedCart (#{__FILE__})"
    assert_includes error.message, "GET /routed"
  end

  def test_refuses_a_component_without_selector
    error = assert_raises(Boto::Web::RegistryError) { Boto::Web::Registry.new(components: [UnselectedCart]) }

    assert_includes error.message, "RegistryTest::UnselectedCart (#{__FILE__})"
  end

  def test_registry_is_frozen_after_it_is_built
    registry = Boto::Web::Registry.new(components: [Painel::Components::Cart], views: [Painel::Orders::Show],
                                                  locator: FOUND)

    assert_predicate registry, :frozen?
    assert_predicate registry.components, :frozen?
    assert_predicate registry.views, :frozen?
  end

  def test_refuses_a_page_without_its_template
    error = assert_raises(Boto::Web::RegistryError) do
      Boto::Web::Registry.new(views: [Painel::Orders::Show], locator: MISSING)
    end

    assert_equal "RegistryTest::Painel::Orders::Show has no template: /missing/orders/show.html.erb", error.message
  end

  def test_refuses_a_page_under_a_version_folder
    error = assert_raises(Boto::Web::RegistryError) { Boto::Web::Registry.from_namespace(Versioned, locator: FOUND) }

    assert_includes error.message, "RegistryTest::Versioned::V2::Home is under a version folder (v2)"
  end
end
