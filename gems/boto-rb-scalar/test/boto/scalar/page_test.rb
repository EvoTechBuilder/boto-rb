# frozen_string_literal: true

require "test_helper"
require "json"

class ScalarPageTest < Minitest::Test
  ASSETS_PATH = "/scalar/assets/1.85.0"

  def test_html_references_assets_under_assets_path
    html = page.html

    assert_includes html, %(<link rel="icon" href="#{ASSETS_PATH}/ruby.svg">)
    assert_includes html, %(<link rel="stylesheet" href="#{ASSETS_PATH}/boto.css">)
    assert_includes html, %(<script src="#{ASSETS_PATH}/standalone.js"></script>)
    assert_includes html, %(<script src="#{ASSETS_PATH}/initializer.js"></script>)
    assert_includes html, '<div id="app"></div>'
  end

  def test_html_escapes_title
    assert_includes page(title: "<x>").html, "<title>&lt;x&gt;</title>"
  end

  def test_html_has_no_inline_script_or_style
    html = page.html

    refute_match(/<script(?![^>]*\ssrc=)/, html)
    refute_match(/\sstyle=/, html)
  end

  def test_html_and_initializer_are_frozen
    assert_predicate page.html, :frozen?
    assert_predicate page.initializer_js, :frozen?
  end

  def test_initializer_creates_the_reference_in_the_app_element
    assert_includes page.initializer_js, 'window.Scalar.createApiReference("#app", {'
  end

  def test_initializer_embeds_document_url_as_json
    js = page(document_url: "/scalar/openapi.json").initializer_js

    assert_includes js, '"url":"/scalar/openapi.json"'
  end

  def test_initializer_turns_off_telemetry_proxy_agent_and_mcp
    js = page.initializer_js

    assert_includes js, '"telemetry":false'
    assert_includes js, '"proxyUrl":""'
    assert_includes js, '"agent":{"disabled":true}'
    assert_includes js, '"mcp":{"disabled":true}'
    assert_includes js, '"showDeveloperTools":"never"'
    assert_includes js, '"showToolbar":"never"'
  end

  def test_initializer_escapes_closing_tags_in_url
    js = page(document_url: "/x</script><b>").initializer_js

    refute_includes js, "</"
    assert_includes js, '"/x<\/script><b>"'
  end

  def test_initializer_embeds_sources_instead_of_url
    sources = [{ title: "v2", slug: "v2", url: "/openapi/v2.json", default: true }]
    config = JSON.parse(sources_page(sources).initializer_js[/\{.*\}/])

    assert_equal sources.map { |source| source.transform_keys(&:to_s) }, config["sources"]
    refute config.key?("url")
  end

  def test_sources_keep_the_options_off
    js = sources_page([]).initializer_js

    assert_includes js, JSON.generate(Boto::Scalar::Page::CONFIG)[1..-2]
  end

  private

  def sources_page(sources)
    Boto::Scalar::Page.new(title: "Pedidos API", sources: sources, assets_path: ASSETS_PATH)
  end

  def page(title: "Pedidos API", document_url: "/scalar/openapi.json")
    Boto::Scalar::Page.new(title: title, document_url: document_url, assets_path: ASSETS_PATH)
  end
end
