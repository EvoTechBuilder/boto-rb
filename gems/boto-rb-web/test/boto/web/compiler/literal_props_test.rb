# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "support/templates/literal_tag"

# The plain attributes of a component's tag that name its props, on the server and in the browser's module.
class LiteralPropsTest < Minitest::Test
  Page = Class.new(Boto::Component) do
    state :names, [String], default: %w[Ana]
  end
  REGISTRY = Boto::Web::Registry.new(components: [LiteralTag])
  Error = Boto::Web::Compiler::Error

  def test_a_literal_is_the_value_of_the_prop_coerced_by_its_type
    source = sources(%(<boto-literal-tag tone="warning" size="3" solid="true"></boto-literal-tag>))

    assert_equal({ "tone" => "'warning'", "size" => "3", "solid" => "true" }, source)
  end

  def test_a_bare_attribute_is_true
    assert_equal({ "solid" => "true" }, sources("<boto-literal-tag solid></boto-literal-tag>"))
  end

  def test_a_quote_in_the_text_is_escaped
    assert_equal({ "tone" => %q('it\'s') }, sources(%(<boto-literal-tag tone="it's"></boto-literal-tag>)))
  end

  def test_a_value_the_type_refuses_stops_with_the_line
    error = assert_raises(Error) { analyze(%(\n<boto-literal-tag tone="wrong"></boto-literal-tag>)) }

    assert_includes error.message, "page.html.erb:2: tone=\"wrong\""
  end

  def test_a_type_with_no_literal_asks_for_an_expression
    error = assert_raises(Error) { analyze(%(<boto-literal-tag on="2026-12-24"></boto-literal-tag>)) }

    assert_includes error.message, %(write [on]="...")
  end

  def test_an_attribute_that_is_no_prop_is_listed_as_ignored
    html = %(<boto-literal-tag class="mt-4" [attr.title]="names.size" (click)="names = []"></boto-literal-tag>)

    assert_equal(%w[class title], analyze(html).ignored_attributes.map(&:name))
  end

  def test_the_track_of_a_component_is_its_key_and_is_not_ignored
    result = analyze(%(<% names.each do |name| %><boto-literal-tag [track]="name"></boto-literal-tag><% end %>))

    assert_empty result.ignored_attributes
    assert_includes Boto::Web::Renderer::ErbSource.new(result).component, %(Boto::Web::Html.attr("data-key", (name)))
  end

  def test_the_default_of_a_prop_is_coerced_and_shared
    tag = LiteralTag.build

    assert_equal ["neutral", 2, false], [tag.tone, tag.size, tag.solid]
    assert_equal "warning", LiteralTag.build(tone: "warning").tone
  end

  def test_a_default_the_type_refuses_stops_the_class
    assert_raises(Boto::Types::Invalid) { Class.new(Boto::Component) { prop :size, Integer, default: "big" } }
  end

  private

  def analyze(html)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "page.html.erb")
      File.write(path, html)
      Boto::Web::Compiler::Analysis.new(Page, registry: REGISTRY, path:).call
    end
  end

  def sources(html)
    tag = analyze(html).tree.flat_map(&:pieces).grep(Boto::Web::Compiler::Directives::Tag).first
    tag.attributes.to_h { [it.name, it.source] }
  end
end
