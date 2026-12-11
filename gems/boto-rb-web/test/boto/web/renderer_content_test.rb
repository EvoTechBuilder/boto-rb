# frozen_string_literal: true

require "test_helper"
require "support/templates/content_card"
require "support/templates/content_field"
require "support/templates/content_bare"
require "support/templates/content_page"
require "support/templates/content_list"
require "support/templates/content_form"
require "support/view_builder"

# The server HTML of a child's content: written by the page, it goes inside the child's <boto-content>.
class RendererContentTest < Minitest::Test
  include ViewBuilder

  SECRET = "0123456789abcdef0123456789abcdef-content"
  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: SECRET)
  REGISTRY = Boto::Web::Registry.new(components: [ContentCard, ContentField, ContentBare])

  def setup
    snapshot = Boto::Web::Snapshot.new(key: KEY, ttl: 12 * 3600)
    @renderer = Boto::Web::Renderer.new(snapshot:, registry: REGISTRY)
  end

  def test_a_child_with_content_is_a_child_of_the_page_for_its_actions
    child_path = Boto::Web::ChildPath.new(renderer: @renderer, registry: REGISTRY, layouts: nil)

    assert_equal ContentCard, child_path.class_at(ContentPage, ["boto-card:0"])
  end

  def test_the_content_goes_inside_the_child_where_its_template_puts_it
    html = @renderer.render(build_view(ContentPage))

    assert_includes html, %(<section class="card"><h2>Pedido</h2><boto-content>) +
                          %(<p>Pedido 42</p><button data-on="click:h1">Fechar</button></boto-content></section>)
  end

  def test_each_variable_of_the_page_reaches_the_content
    html = @renderer.render(build_view(ContentList))

    assert_includes html, "<boto-content>a</boto-content>"
    assert_includes html, "<boto-content>b</boto-content>"
  end

  def test_a_tag_without_content_renders_an_empty_boto_content
    html = @renderer.render(build_view(ContentList))

    assert_includes html, "<boto-content></boto-content>"
  end

  def test_form_fields_inside_the_content_keep_their_attributes
    html = @renderer.render(build_view(ContentForm))
    content = html[%r{<boto-content>(.*?)</boto-content>}m, 1]

    assert_includes content, %(<label for="dish_name">Nome</label>)
    assert_includes content, %(id="dish_name")
    assert_includes content, %(name="name")
    assert_includes content, %(data-model="name")
    assert_includes content, %(aria-describedby="dish_name-error")
  end
end
