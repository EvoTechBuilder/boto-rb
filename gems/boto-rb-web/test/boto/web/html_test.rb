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

  def test_attr_leaves_out_a_url_scheme_that_runs_code_on_every_url_attribute
    urls = ["javascript:x", "vbscript:x", "data:text/html,x", " JaVa\u0001Script:x"]
    %w[href src action formaction poster xlink:href].each do |name|
      urls.each do |url|
        assert_equal "", Html.attr(name, url), "#{name} with #{url}"
      end
    end
  end

  def test_attr_allows_a_data_image_only_in_src
    assert_equal %( src="data:image/png;base64,AA"), Html.attr("src", "data:image/png;base64,AA")
    %w[href action formaction poster xlink:href].each do |name|
      assert_equal "", Html.attr(name, "data:image/png;base64,AA"), name
    end
  end

  def test_attr_keeps_urls_that_are_not_schemes_to_run_code
    assert_equal %( action="/pedidos"), Html.attr("action", "/pedidos")
    assert_equal %( data-link="javascript:ok"), Html.attr("data-link", "javascript:ok")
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
