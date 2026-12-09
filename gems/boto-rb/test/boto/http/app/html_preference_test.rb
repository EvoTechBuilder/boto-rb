# frozen_string_literal: true

require "test_helper"

class Boto::App::HtmlPreferenceTest < Minitest::Test
  def test_text_html_prefers_html
    assert Boto::App::HtmlPreference.html?("text/html")
  end

  def test_html_with_q_values_prefers_html
    assert Boto::App::HtmlPreference.html?("text/html;q=0.9, application/json;q=0.8")
  end

  def test_html_listed_before_json_prefers_html
    assert Boto::App::HtmlPreference.html?("text/html, application/json")
  end

  def test_json_listed_before_html_does_not_prefer_html
    refute Boto::App::HtmlPreference.html?("application/json, text/html")
  end

  def test_json_alone_does_not_prefer_html
    refute Boto::App::HtmlPreference.html?("application/json")
  end

  def test_wildcard_does_not_prefer_html
    refute Boto::App::HtmlPreference.html?("*/*")
  end

  def test_xhtml_is_not_html
    refute Boto::App::HtmlPreference.html?("application/xhtml+xml")
  end

  def test_missing_accept_does_not_prefer_html
    refute Boto::App::HtmlPreference.html?(nil)
  end

  def test_empty_accept_does_not_prefer_html
    refute Boto::App::HtmlPreference.html?("")
  end
end
