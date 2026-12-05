# frozen_string_literal: true

require "test_helper"
require "support/templates/renderer_badge"
require "support/templates/scoped_badge"

class ScopedCssTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-scoped"
  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: SECRET)
  REGISTRY = Boto::Web::Registry.new(components: [ScopedBadge])
  ScopedCss = Boto::Web::ScopedCss

  def scoped(css) = ScopedCss.rewrite(css, "x")

  def test_the_scope_id_is_a_letter_and_eight_hex_digits
    assert_match(/\As[0-9a-f]{8}\z/, ScopedCss.scope_id(ScopedBadge))
  end

  def test_a_simple_selector_gets_the_attribute
    assert_equal ".card[data-x] { color: red; }", scoped(".card { color: red; }")
  end

  def test_each_selector_of_a_list_gets_the_attribute
    assert_equal ".a[data-x], .b[data-x] { color: red; }", scoped(".a, .b { color: red; }")
  end

  def test_a_descendant_selector_is_scoped_on_its_last_compound
    assert_equal ".a .b[data-x] { x: 1; }", scoped(".a .b { x: 1; }")
    assert_equal ".a > .b[data-x] { x: 1; }", scoped(".a > .b { x: 1; }")
  end

  def test_a_pseudo_class_comes_after_the_attribute
    assert_equal "a[data-x]:hover { x: 1; }", scoped("a:hover { x: 1; }")
  end

  def test_a_pseudo_element_comes_after_the_attribute
    assert_equal ".a[data-x]::before { x: 1; }", scoped(".a::before { x: 1; }")
  end

  def test_an_escaped_colon_in_a_class_is_not_a_pseudo
    assert_equal %q(.hover\:x[data-x]:hover { x: 1; }), scoped(%q(.hover\:x:hover { x: 1; }))
  end

  def test_a_combinator_inside_parentheses_does_not_end_the_compound
    assert_equal ".a[data-x]:is(.b .c) { x: 1; }", scoped(".a:is(.b .c) { x: 1; }")
  end

  def test_media_rules_are_scoped_inside
    css = "@media (width >= 40rem) { .a { x: 1; } }"

    assert_equal "@media (width >= 40rem) { .a[data-x] { x: 1; } }", scoped(css)
  end

  def test_keyframes_are_left_alone
    css = "@keyframes spin { from { opacity: 0; } to { opacity: 1; } }"

    assert_equal css, scoped(css)
  end

  def test_statements_without_a_block_are_left_alone
    assert_equal %(@import "tailwindcss"; .a[data-x] { x: 1; }), scoped(%(@import "tailwindcss"; .a { x: 1; }))
  end

  def test_a_component_without_css_has_no_attribute
    assert_nil ScopedCss.attribute(RendererBadge)
    assert_nil ScopedCss.component_css(RendererBadge)
  end

  def test_a_component_with_css_reads_the_file_next_to_its_rb
    assert_includes ScopedCss.component_css(ScopedBadge), ".badge {"
    assert_equal "data-#{ScopedCss.scope_id(ScopedBadge)}", ScopedCss.attribute(ScopedBadge)
  end

  def test_the_renderer_puts_the_attribute_of_the_class_on_its_tags
    renderer = Boto::Web::Renderer.new(snapshot: Boto::Web::Snapshot.new(key: KEY, ttl: 3600),
                                       registry: REGISTRY, scope: ->(klass) { ScopedCss.attribute(klass) })
    attribute = ScopedCss.attribute(ScopedBadge)

    assert_includes renderer.render(ScopedBadge.build(label: "Novo")), %(<span #{attribute} class="badge">Novo</span>)
  end
end
