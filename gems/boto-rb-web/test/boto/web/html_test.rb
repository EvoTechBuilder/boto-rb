# frozen_string_literal: true

require "test_helper"

class HtmlTest < Minitest::Test
  Html = Boto::Web::Html

  def test_attr_is_omitted_for_nil_and_false
    assert_equal "", Html.attr("value", nil)
    assert_equal "", Html.attr("value", false)
    assert_equal ' value="0"', Html.attr("value", 0)
  end

  def test_attr_leaves_out_a_javascript_url_behind_control_characters
    ["\u0001javascript:alert(1)", "\u0000java\tscript:x", " JaVaScript:x"].each do |url|
      assert_equal "", Html.attr("href", url)
    end
    assert_equal %( href="/orders?q=1"), Html.attr("href", "/orders?q=1")
  end

  def test_bool_attr_is_a_presence
    assert_equal " disabled", Html.bool_attr("disabled", true)
    assert_equal "", Html.bool_attr("disabled", nil)
  end

  def test_class_attr_adds_the_true_names_to_the_static_class
    assert_equal ' class="a b c"', Html.class_attr("a", [["b", true], ["x", false], ["c", 1]])
    assert_equal "", Html.class_attr(nil, [["x", false]])
  end

  def test_style_attr_adds_the_declarations_after_the_static_style
    assert_equal ' style="color: red; width: 10px;"', Html.style_attr("color: red", [%w[width 10px], ["top", nil]])
  end

  def test_locals_attr_escapes_the_json_for_a_single_quoted_attribute
    assert_equal %( data-locals='{"name":"a&#39;b&lt;c&gt;"}'), Html.locals_attr({ name: "a'b<c>" })
    assert_equal "", Html.locals_attr({})
  end

  def test_locals_attr_writes_decimals_as_strings
    assert_equal %( data-locals='{"price":"1.5"}'), Html.locals_attr({ price: BigDecimal("1.5") })
  end
end
