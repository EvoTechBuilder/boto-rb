# frozen_string_literal: true

require "test_helper"
require "support/templates/renderer_badge"
require "support/templates/renderer_cart"
require "support/templates/scoped_badge"
require "support/templates/writer_live_page"

class ModulesTest < Minitest::Test
  REGISTRY = Boto::Web::Registry.new(components: [RendererBadge, ScopedBadge], views: [WriterLivePage])

  def setup
    @modules = Boto::Web::Modules.new(registry: REGISTRY)
  end

  def test_a_registered_component_gets_its_module
    assert_includes @modules.fetch("RendererBadge"), "export const render = "
  end

  def test_a_view_gets_its_module_too
    assert_includes @modules.fetch("WriterLivePage"), "export const live = true;"
  end

  def test_each_class_is_compiled_once_and_kept
    first = @modules.fetch("RendererBadge")

    assert_same first, @modules.fetch("RendererBadge")
  end

  def test_a_name_outside_the_registry_has_no_module
    assert_nil @modules.fetch("RendererCart")
    assert_nil @modules.fetch("Kernel")
    assert_nil @modules.fetch("Object")
  end

  def test_clear_forgets_the_compiled_modules
    first = @modules.fetch("RendererBadge")
    @modules.clear

    refute_same first, @modules.fetch("RendererBadge")
  end

  def test_the_client_helpers_reach_the_module_of_each_class
    helpers = { shout: "(text) => text" }
    modules = Boto::Web::Modules.new(registry: REGISTRY, client_helpers: helpers)

    assert_includes modules.fetch("RendererBadge"), "const P = Object.freeze({ shout: (text) => text });"
  end

  def test_the_scope_of_each_class_reaches_its_module
    modules = Boto::Web::Modules.new(registry: REGISTRY, scope: ->(_klass) { "data-scoped" })

    assert_includes modules.fetch("RendererBadge"), "<span data-scoped"
  end
end
