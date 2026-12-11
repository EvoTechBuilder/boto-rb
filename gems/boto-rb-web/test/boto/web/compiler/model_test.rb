# frozen_string_literal: true

require "test_helper"
require "support/templates/model_field"
require "support/templates/model_form"
require "support/templates/model_unbound"
require "support/templates/content_field"

# [(model)] on a component tag: the component must declare a model, and the parent's value must be a state.
class ModelCompilerTest < Minitest::Test
  Analysis = Boto::Web::Compiler::Analysis
  Error = Boto::Web::Compiler::Error
  REGISTRY = Boto::Web::Registry.new(components: [ModelField, ContentField])

  def test_a_model_binds_a_component_that_declares_one
    assert_includes Analysis.new(ModelForm, registry: REGISTRY).call.deps, :name
  end

  def test_a_model_on_a_component_without_one_is_an_error
    error = assert_raises(Error) { Analysis.new(ModelUnbound, registry: REGISTRY).call }

    assert_includes error.message, "model_unbound.html.erb:1:"
    assert_includes error.message, "<boto-field> has no model"
  end
end
