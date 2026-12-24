# frozen_string_literal: true

require "test_helper"
require "support/templates/analysis_cart"
require "support/templates/analysis_page"
require "support/templates/content_card"
require "support/templates/content_field"
require "support/templates/content_bare"
require "support/templates/content_page"
require "support/templates/content_in_view"
require "support/templates/content_unclosed"

# The content of a component tag, as the analysis gives it to the page that wrote it.
class ContentTest < Minitest::Test
  Analysis = Boto::Web::Compiler::Analysis
  Template = Boto::Web::Compiler::Template
  Error = Boto::Web::Compiler::Error
  Registry = Boto::Web::Registry

  REGISTRY = Registry.new(components: [ContentCard, ContentField, ContentBare, AnalysisCart])

  def analyze(klass, registry: REGISTRY) = Analysis.new(klass, registry:).call

  def contents(result) = result.tree.grep(Analysis::ChildContent)

  def test_the_content_of_a_tag_is_the_child_content_of_the_page
    content = contents(analyze(ContentPage)).first

    assert_equal ContentCard, content.tag.child
    assert_equal "c1", content.id
    assert_equal %w[note], content.children.grep(Template::Output).map(&:source)
  end

  def test_a_handler_inside_the_content_is_the_page_handler
    result = analyze(ContentPage)

    assert_equal "close", result.handlers.fetch("h1").source
  end

  def test_a_state_read_inside_the_content_is_a_dep_of_the_page
    assert_includes analyze(ContentPage).deps, :note
  end

  def test_a_tag_with_blank_content_is_plain_markup
    result = analyze(AnalysisPage)

    assert_empty contents(result)
  end

  def test_content_in_a_view_is_an_error
    error = assert_raises(Error) { analyze(ContentInView) }

    assert_includes error.message, "content_in_view.html.erb:1:"
    assert_includes error.message, "<%= content %> only works in a component"
  end

  def test_a_component_tag_with_no_closing_tag_is_an_error
    error = assert_raises(Error) { analyze(ContentUnclosed) }

    assert_includes error.message, "content_unclosed.html.erb:1:"
    assert_includes error.message, "<boto-card> has no closing tag"
  end

  def test_a_component_inside_another_of_the_same_tag_keeps_its_own_content
    html = "<boto-card>a<boto-card>b<boto-card></boto-card></boto-card>c</boto-card>d"
    nesting = Boto::Web::Compiler::Nesting.new(registry: REGISTRY, path: "x.html.erb")
    outer, after = nesting.call([Template::Text.new(html:, line: 1)])

    assert_equal ["a", Boto::Web::Compiler::Nesting::Nested, "c"],
                 outer.children.map { it.is_a?(Template::Text) ? it.html : it.class }
    assert_equal "d", after.html
  end

  def test_the_template_parses_content_as_its_own_node
    nodes = Template.parse("a<%= content %>b", path: "x.html.erb")

    assert_instance_of Template::Content, nodes[1]
  end
end
