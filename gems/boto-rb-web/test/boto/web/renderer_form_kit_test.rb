# frozen_string_literal: true

require "test_helper"
require "support/templates/form_kit_button"
require "support/templates/form_kit_field"
require "support/templates/form_kit_form"
require "support/view_builder"

# The server HTML of a form whose field is a component: the component gets the field's state as its model.
class RendererFormKitTest < Minitest::Test
  include ViewBuilder

  SECRET = "0123456789abcdef0123456789abcdef-renderer-form-kit"
  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: SECRET)
  REGISTRY = Boto::Web::Registry.new(components: [FormKitField, FormKitButton])

  def setup
    snapshot = Boto::Web::Snapshot.new(key: KEY, ttl: 12 * 3600)
    @renderer = Boto::Web::Renderer.new(snapshot:, registry: REGISTRY)
  end

  def test_the_field_component_shows_the_state_of_the_field
    html = render_form(name: "Bia")

    assert_includes html, %(data-model="name" data-model-name="value")
    assert_includes html, %(<input data-model="value" value="Bia">)
  end

  def test_the_submit_text_is_the_content_of_its_button_component
    assert_includes render_form(name: "Bia"), %(<button type="submit"><boto-content>Salvar</boto-content></button>)
  end

  private

  def render_form(states)
    @renderer.render(build_view(FormKitFixture::Form, states:))
  end
end
