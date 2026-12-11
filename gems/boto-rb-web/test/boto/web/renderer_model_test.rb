# frozen_string_literal: true

require "test_helper"
require "support/templates/model_field"
require "support/templates/model_form"
require "support/view_builder"

# The server HTML of a child bound with [(model)]: its state is the parent's value, and the tag says where it goes.
class RendererModelTest < Minitest::Test
  include ViewBuilder

  SECRET = "0123456789abcdef0123456789abcdef-renderer-model"
  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: SECRET)
  REGISTRY = Boto::Web::Registry.new(components: [ModelField])

  def setup
    snapshot = Boto::Web::Snapshot.new(key: KEY, ttl: 12 * 3600)
    @renderer = Boto::Web::Renderer.new(snapshot:, registry: REGISTRY)
  end

  def test_the_child_gets_the_parent_state_as_its_model
    html = @renderer.render(build_view(ModelForm, states: { name: "Bia" }))

    assert_includes html, %(<input data-model="value" value="Bia">)
  end

  def test_the_child_root_names_the_parent_state_and_its_model
    html = @renderer.render(build_view(ModelForm, states: { name: "Bia" }))

    assert_includes html, %(data-model="name" data-model-name="value")
  end

  def test_the_child_inputs_carry_the_model_value_for_the_browser
    html = @renderer.render(build_view(ModelForm, states: { name: "Bia" }))

    assert_includes html, %(data-inputs="{&quot;label&quot;:&quot;Nome&quot;,&quot;value&quot;:&quot;Bia&quot;}")
  end
end
