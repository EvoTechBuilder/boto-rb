# frozen_string_literal: true

require "test_helper"
require "support/templates/model_field"

# The model travels with a child's inputs: coerced like one, and dumped only when the parent binds it.
class ModelInputsTest < Minitest::Test
  Inputs = Boto::Web::Snapshot::Inputs
  SECRET = "0123456789abcdef0123456789abcdef-model-inputs"
  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: SECRET)

  def setup
    @snapshot = Boto::Web::Snapshot.new(key: KEY, ttl: 12 * 3600)
    @field = ModelField.build(value: "Ana", label: "Nome")
  end

  def test_coerce_takes_the_model_as_a_state_value
    assert_equal({ value: "Ana", label: "Nome" }, Inputs.coerce(ModelField, { "value" => "Ana", "label" => "Nome" }))
  end

  def test_child_dump_leaves_the_model_out_when_the_parent_does_not_bind_it
    assert_equal({ "label" => "Nome" }, Inputs.child_dump(@field, label: "Nome"))
  end

  def test_child_dump_carries_the_model_when_the_parent_binds_it
    assert_equal({ "label" => "Nome", "value" => "Ana" }, Inputs.child_dump(@field, label: "Nome", value: "Ana"))
  end

  def test_a_refresh_with_the_model_sets_the_state_and_not_an_input
    token = @snapshot.dump(@field)

    refreshed = @snapshot.load(token, inputs: { "value" => "Bia", "label" => "Nome" })

    assert_equal "Bia", refreshed.value
    assert_equal "Nome", refreshed.label
    refute_includes refreshed.instance_variable_get(:@inputs), :value
  end
end
