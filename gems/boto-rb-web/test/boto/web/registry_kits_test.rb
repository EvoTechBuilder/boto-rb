# frozen_string_literal: true

require "test_helper"
require "support/kit_helper"
require "support/kit_clashkit"

class RegistryKitsTest < Minitest::Test
  include KitHelper

  FakeDependency = Struct.new(:name, :groups)

  module Shop
    module Components
      class Cart < Boto::Component
        selector "boto-cart"
      end
    end
  end

  class ProjectCard < Boto::Component
    selector "tk-card"
  end

  def setup
    mount_testkit
  end

  def card = Boto::UI::Testkit::Components::Card

  def input = Boto::UI::Testkit::Components::Input

  def clash_card = Boto::UI::Clashkit::Components::Card

  def test_a_kit_component_answers_to_the_prefixed_selector
    registry = Boto::Web::Registry.new(components: [card], kits: [testkit_kit])

    assert_same card, registry.component_for("tk-card")
    assert_nil registry.component_for("card")
  end

  def test_a_kit_without_prefix_keeps_its_selector
    kit = Boto::Web::UI::Kit.new(name: :clashkit, prefix: nil, root: "/unused", gem_name: "boto-ui-clashkit")
    registry = Boto::Web::Registry.new(components: [clash_card], kits: [kit])

    assert_same clash_card, registry.component_for("card")
  end

  def test_from_namespace_adds_the_kit_components_next_to_the_project_ones
    registry = Boto::Web::Registry.from_namespace(Shop, kits: [testkit_kit])

    assert_equal Shop::Components::Cart, registry.component_for("boto-cart")
    assert_equal card, registry.component_for("tk-card")
    assert_equal input, registry.component_for("tk-input")
  end

  def test_a_kit_that_did_not_mount_adds_no_component
    ghost = Boto::Web::UI::Kit.new(name: :ghost, prefix: "gh", root: "/unused", gem_name: nil)
    registry = Boto::Web::Registry.from_namespace(Shop, kits: [ghost])

    assert_equal [Shop::Components::Cart], registry.components
  end

  def test_a_project_selector_equal_to_a_kit_selector_is_refused
    error = assert_raises(Boto::Web::RegistryError) do
      Boto::Web::Registry.new(components: [ProjectCard, card], kits: [testkit_kit])
    end

    assert_includes error.message, %(selector "tk-card" is declared twice)
    assert_includes error.message, "RegistryKitsTest::ProjectCard"
    assert_includes error.message, "Boto::UI::Testkit::Components::Card"
    assert_includes error.message, "gem boto-ui-testkit"
  end

  def test_two_kits_with_the_same_selector_are_refused
    clash = Boto::Web::UI::Kit.new(name: :clashkit, prefix: "tk", root: "/unused", gem_name: "boto-ui-clashkit")
    error = assert_raises(Boto::Web::RegistryError) do
      Boto::Web::Registry.new(components: [card, clash_card], kits: [testkit_kit, clash])
    end

    assert_includes error.message, "gem boto-ui-clashkit"
    assert_includes error.message, "gem boto-ui-testkit"
  end

  def test_the_kit_template_comes_from_the_gem_folder
    locator = Boto::Web::TemplateLocator.new(nil, kits: [testkit_kit])

    assert_equal File.join(TESTKIT_ROOT, "src/views/_components/card.html.erb"), locator.template(card)
    assert_nil locator.css(card)
  end

  def test_a_group_without_the_kit_gem_does_not_get_the_kit
    dependencies = -> { [FakeDependency.new("boto-ui-testkit", [:boto_project_outro])] }

    assert_empty Boto::Web::UI.for_project(:boto_project_painel, kits: [testkit_kit], dependencies:)
  end
end
