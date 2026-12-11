# frozen_string_literal: true

require "test_helper"
require "support/kit_helper"
require "support/templates/kit_page"
require "support/view_builder"

# A view that uses a kit's components by their prefixed tags: the server renders them from the gem's templates.
class RendererKitTest < Minitest::Test
  include KitHelper
  include ViewBuilder

  SECRET = "0123456789abcdef0123456789abcdef-kits"
  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: SECRET)

  def setup
    mount_testkit
    kit = testkit_kit
    registry = Boto::Web::Registry.new(
      components: [Boto::UI::Testkit::Components::Card, Boto::UI::Testkit::Components::Input],
      views: [KitPage], locator: Boto::Web::TemplateLocator.new(nil, kits: [kit]), kits: [kit]
    )
    snapshot = Boto::Web::Snapshot.new(key: KEY, ttl: 12 * 3600)
    @renderer = Boto::Web::Renderer.new(snapshot:, registry:)
  end

  def test_a_kit_card_renders_its_title_and_its_content
    html = @renderer.render(build_view(KitPage))

    assert_includes html, "<h2>Pedido</h2>"
    assert_includes html, "<boto-content>conteúdo</boto-content>"
  end

  def test_a_kit_input_binds_the_model_of_the_page
    html = @renderer.render(build_view(KitPage))

    assert_includes html, %(data-model="name")
  end
end
