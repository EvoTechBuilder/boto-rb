# frozen_string_literal: true

require "test_helper"
require "support/templates/model_field"
require "support/templates/content_field"

# The model of a component: a state the parent's [(model)] binds, one per component.
class ModelComponentTest < Minitest::Test
  def test_a_model_is_a_state_that_is_not_required
    state = ModelField.definition.states.fetch(:value)

    assert_equal :value, ModelField.definition.model_name
    refute state.required
    assert_nil state.default_value
  end

  def test_a_component_without_a_model_has_no_model_name
    assert_nil ContentField.definition.model_name
  end

  def test_a_second_model_is_an_error
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Component) do
        model :value, String
        model :other, String
      end
    end

    assert_includes error.message, "declares its model twice"
  end

  def test_build_takes_the_model_as_its_state
    field = ModelField.build(value: "Ana", label: "Nome")

    assert_equal "Ana", field.value
    assert_equal "Nome", field.label
  end

  def test_build_coerces_the_model_by_its_type
    counter = Class.new(Boto::Component) { model :count, Integer }.build(count: "5")

    assert_equal 5, counter.count
  end
end
