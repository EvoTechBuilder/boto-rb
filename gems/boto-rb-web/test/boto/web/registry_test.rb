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

    module Views
      module Orders
        class Show < Boto::View
          get "/orders/:id"
          param :id, Integer
        end
      end
    end
  end

  class DuplicateCart < Boto::Component
    selector "boto-cart"
  end

  class RoutedCart < Boto::View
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
    registry = Boto::Web::Registry.new(views: [Painel::Views::Orders::Show])

    assert_equal [Painel::Views::Orders::Show], registry.views
    assert_empty registry.components
  end

  def test_from_namespace_collects_components_and_views
    registry = Boto::Web::Registry.from_namespace(Painel)

    assert_equal [Painel::Components::Badge, Painel::Components::Cart], registry.components.sort_by(&:name)
    assert_equal [Painel::Views::Orders::Show], registry.views
    assert_equal Painel::Components::Cart, registry.component_for("boto-cart")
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
    registry = Boto::Web::Registry.new(components: [Painel::Components::Cart], views: [Painel::Views::Orders::Show])

    assert_predicate registry, :frozen?
    assert_predicate registry.components, :frozen?
    assert_predicate registry.views, :frozen?
  end
end
