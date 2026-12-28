# frozen_string_literal: true

require "test_helper"
require "support/templates/renderer_cart"
require "support/templates/renderer_page"
require "support/templates/renderer_badge"
require "support/templates/renderer_note"
require "support/templates/renderer_quirks"
require "support/templates/renderer_list"
require "support/templates/renderer_price"
require "support/templates/renderer_total"
require "support/templates/renderer_helper"
require "support/templates/renderer_csrf"
require "support/templates/renderer_accents"

class RendererTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-renderer"
  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: SECRET)
  ITEMS = [{ id: 1, name: "Caf<script>", price: BigDecimal("10") }].freeze
  REGISTRY = Boto::Web::Registry.new(components: [RendererBadge, RendererPrice])

  def setup
    @snapshot = Boto::Web::Snapshot.new(key: KEY, ttl: 12 * 3600)
    @renderer = Boto::Web::Renderer.new(snapshot: @snapshot, registry: REGISTRY)
  end

  def cart(**attrs) = RendererCart.build(open: true, items: ITEMS, **attrs)

  def test_a_component_with_css_puts_its_scope_first_on_every_tag
    renderer = Boto::Web::Renderer.new(snapshot: @snapshot, registry: REGISTRY, scope: ->(_klass) { "data-s1a2b3c" })
    html = renderer.render(RendererBadge.build(count: 1))

    assert_includes html, %(<span data-s1a2b3c data-on="click:h1">Itens: 1</span>)
  end

  def test_the_cart_renders_its_directives
    html = @renderer.render(cart(coupon: "ABC", error: "oops"))

    assert_includes html, %(<button data-on="click:h1" aria-expanded="true">)
    assert_includes html, %(<input placeholder="Cupom" data-on="keyup.enter:h3" data-model="coupon" value="ABC">)
    assert_includes html, %(<p data-enter="fade-in" data-on="click:h2" data-locals='{"i":0}' data-key="1">)
    assert_includes html, %(<aside data-enter="slide-in" data-leave="slide-out">)
    assert_includes html, %(<p class="error active failed">oops</p>)
  end

  def test_accented_text_in_the_code_of_the_template_renders_in_utf8
    html = @renderer.render(RendererAccents.build)

    assert_equal [Encoding::UTF_8, "<p>Olá, João</p>"], [html.encoding, html.strip]
  end

  def test_a_boolean_attribute_is_present_only_when_true
    with_coupon = @renderer.render(RendererCart.build(open: true, items: [], coupon: "X"))
    without = @renderer.render(RendererCart.build(open: true, items: []))
    full = @renderer.render(cart)

    assert_includes with_coupon, "<p hidden>Carrinho vazio</p>"
    assert_includes without, "<p>Carrinho vazio</p>"
    assert_includes full, %(<button data-on="click:h4">Aplicar</button>)
  end

  def test_class_map_is_added_to_the_static_class
    html = @renderer.render(cart(error: "boom"))
    assert_includes html, %(class="error active failed")

    closed = @renderer.render(RendererCart.build(open: false, items: []))
    refute_includes closed, "active"
  end

  def test_a_checkbox_model_is_checked_by_its_state
    assert_includes @renderer.render(cart), %(<input type="checkbox" data-model="open" checked>)
    assert_includes @renderer.render(RendererCart.build(open: true, items: ITEMS, coupon: "X")),
                    %(data-model="open" checked)
  end

  def test_output_is_escaped
    html = @renderer.render(cart)

    assert_includes html, "Caf&lt;script&gt; - R$ 10,00"
    refute_includes html, "<script>"
  end

  def test_a_javascript_href_is_omitted
    html = @renderer.render(cart(link: "javascript:alert(1)"))

    refute_includes html, "href"
    assert_includes html, "<a>Ver</a>"
  end

  def test_a_safe_href_is_written
    html = @renderer.render(cart(link: "https://example.com"))

    assert_includes html, %(<a href="https://example.com">Ver</a>)
  end

  def test_only_the_server_output_is_wrapped_with_its_deps
    html = @renderer.render(cart)

    assert_includes html,
                    %(<p>Frete: <boto-block data-block="b1" data-deps="items coupon" style="display:contents">10</boto-block></p>)
    assert_equal 1, html.scan("<boto-block").size
  end

  def test_nothing_is_wrapped_in_the_empty_branch
    html = @renderer.render(RendererCart.build(open: true, items: []))

    assert_includes html, "<p>Carrinho vazio</p>"
    refute_includes html, "boto-block"
  end

  def test_a_block_renders_the_output_alone
    assert_equal "10", @renderer.render_block(cart, "b1")
  end

  def test_a_child_path_is_the_same_in_a_block_and_in_the_full_render
    list = RendererList.build(items: ITEMS + [{ id: 2, name: "Cha", price: BigDecimal("3") }])
    full = @renderer.render(list)
    block = @renderer.render_block(list, "b1")

    assert_includes full, %(data-path="boto-badge:0.0")
    assert_includes full, %(data-path="boto-badge:0.1")
    assert_includes block, %(data-path="boto-badge:0.0")
    assert_includes block, %(data-path="boto-badge:0.1")
    assert_includes full, %(data-path="boto-badge:1")
    refute_includes block, %(data-path="boto-badge:1")
  end

  def test_a_child_renders_with_its_path_and_a_snapshot_that_loads
    html = @renderer.render(RendererPage.build(open: true, items: []))
    token = html[/data-path="boto-badge:0" data-snapshot="([^"]+)"/, 1]
    badge = @snapshot.load(token.gsub("&quot;", '"'))

    assert_includes html, %(data-component="RendererBadge")
    assert_includes html, %(data-on="checked_out:h1")
    assert_equal 0, badge.count
    assert_includes html, %(data-path="boto-badge:1")
  end

  def test_the_child_gets_its_inputs_from_the_parent
    html = @renderer.render(RendererPage.build(open: true, items: ITEMS))
    token = html[/data-path="boto-badge:0" data-snapshot="([^"]+)"/, 1]

    assert_equal 1, @snapshot.load(token).count
    assert_includes html, "Itens: 1"
  end

  def test_the_child_inputs_ride_in_data_inputs_in_the_snapshot_format
    html = @renderer.render(RendererPage.build(open: true, items: ITEMS))

    assert_includes html, %(data-inputs="{&quot;count&quot;:1}")
    assert_includes html, %(data-inputs="{&quot;count&quot;:2}")
    assert_equal 2, html.scan("data-inputs=").size
  end

  def test_a_decimal_input_is_written_as_a_string_in_data_inputs
    html = @renderer.render(RendererTotal.build(total: BigDecimal("10.5")))

    assert_includes html, %(data-inputs="{&quot;amount&quot;:&quot;10.5&quot;}")
    assert_includes html, "<b>10.5</b>"
  end

  def test_a_project_helper_handed_by_argument_is_callable_in_the_template
    renderer = Boto::Web::Renderer.new(snapshot: @snapshot, registry: REGISTRY, helpers: [RendererShout])

    html = renderer.render(RendererHelper.build(word: "boa"))

    assert_includes html, "BOA!"
  end

  def test_a_client_helper_is_called_on_the_server_too
    renderer = Boto::Web::Renderer.new(snapshot: @snapshot, registry: REGISTRY, helpers: [RendererClientShout],
                                       client_helper_names: [:shout])

    assert_includes renderer.render(RendererHelper.build(word: "boa")), "boa!"
  end

  def test_a_static_value_with_the_erb_closing_tag_is_written_as_is
    html = @renderer.render(RendererQuirks.build(n: 2))

    assert_includes html, %(<input placeholder="100%> off" title="2">)
  end

  def test_rendering_again_reuses_the_context_class_and_defines_no_methods
    @renderer.render(cart)
    context_class = @renderer.context_class(RendererCart)
    methods = context_class.instance_methods(false).sort
    context = context_class.new(cart, @renderer)

    @renderer.render(cart)

    assert_same context_class, @renderer.context_class(RendererCart)
    assert_equal methods, context_class.instance_methods(false).sort
    assert_empty context.singleton_methods
  end

  def test_a_block_renders_only_its_own_html
    note = RendererNote.build(items: ITEMS)

    html = @renderer.render_block(note, "b1")

    assert_includes html, "<p>1 itens</p>"
    refute_includes html, "<section>"
    assert_includes @renderer.render(note), %(<boto-block data-block="b1" data-deps="items" style="display:contents">)
  end

  def test_csrf_token_is_nil_in_a_component_built_without_an_app
    html = @renderer.render(RendererCsrf.build)

    refute_includes html, "value="
  end

  def test_csrf_token_comes_from_the_invoker_of_the_request
    env = { Boto::Plugins::Sessions::SESSION_ENV => {} }
    invoker = Boto::Web::EndpointInvoker.new(nil, env)

    html = @renderer.render(RendererCsrf.build(invoker:))

    assert_includes html, %(value="#{invoker.csrf_token}")
  end
end
