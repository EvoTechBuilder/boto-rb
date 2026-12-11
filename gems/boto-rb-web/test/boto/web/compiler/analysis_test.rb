# frozen_string_literal: true

require "test_helper"
require "support/templates/analysis_handlers"
require "support/templates/analysis_invalid"
require "support/templates/analysis_nested"
require "support/templates/analysis_constant"
require "support/templates/analysis_output"
require "support/templates/analysis_root"
require "support/templates/analysis_cart"
require "support/templates/analysis_page"
require "support/templates/analysis_open_child"
require "support/templates/analysis_accents"
require "support/templates/analysis_server_reads"

class AnalysisTest < Minitest::Test
  Analysis = Boto::Web::Compiler::Analysis
  Template = Boto::Web::Compiler::Template
  Directives = Boto::Web::Compiler::Directives
  Error = Boto::Web::Compiler::Error
  Registry = Boto::Web::Registry

  def analyze(klass, **options) = Analysis.new(klass, **options).call

  def cart_registry = Registry.new(components: [AnalysisCart])

  def tags_of(result) = result.tree.grep(Analysis::Markup).flat_map(&:pieces).grep(Directives::Tag)

  def test_handlers_are_numbered_in_document_order_by_kind
    handlers = analyze(AnalysisHandlers).handlers

    assert_equal %w[h1 h2 h3], handlers.keys
    assert_equal [:assign, "open = !open"], [handlers["h1"].kind, handlers["h1"].source]
    assert_equal [:action, "apply_coupon"], [handlers["h2"].kind, handlers["h2"].source]
    assert_equal [:action, "remove(index: i)"], [handlers["h3"].kind, handlers["h3"].source]
  end

  def test_a_handler_in_each_keeps_only_the_locals_it_uses
    handler = analyze(AnalysisHandlers).handlers["h3"]

    assert_equal [:i], handler.locals
  end

  def test_a_handler_that_is_neither_action_nor_assignment_is_an_error
    error = assert_raises(Error) { analyze(AnalysisInvalid) }

    assert_includes error.message, "analysis_invalid.html.erb:1:"
    assert_includes error.message, "must be an action or an assignment"
  end

  def test_a_server_output_in_an_if_is_a_block_of_its_own_and_the_if_stays_in_the_browser
    result = analyze(AnalysisConstant)
    the_if = result.tree.first
    output = the_if.branches.first[1].grep(Template::Output).first
    block = result.blocks.fetch(output.block)

    assert_nil the_if.block
    assert_equal "b1", block.id
    assert_equal [:items, :coupon], block.deps
    assert_instance_of Template::Output, block.node
  end

  def test_a_server_output_at_the_root_is_a_block_of_its_own
    result = analyze(AnalysisOutput)
    output = result.tree.grep(Template::Output).first

    assert_equal ["b1"], result.blocks.values.map(&:id)
    refute result.blocks.key?(0)
    assert_equal "b1", result.blocks.fetch(output.block).id
  end

  def test_a_server_expression_in_an_inner_each_marks_the_outer_each
    result = analyze(AnalysisNested)

    assert_equal ["b1"], result.blocks.values.map(&:id)
    assert_equal "items", result.blocks.values.first.node.collection
  end

  def test_a_server_expression_at_the_root_makes_the_root_the_block
    result = analyze(AnalysisRoot)
    root = result.blocks.fetch(0)

    assert_equal "b1", root.id
    assert_instance_of Array, root.node
    assert_equal [:items], root.deps
  end

  def test_a_read_the_browser_cannot_run_is_listed_with_its_line
    reads = analyze(AnalysisServerReads).server_reads

    assert_equal [1, 2, 6], reads.map(&:line)
    assert_equal "AnalysisShipping.quote(item)", reads.last.source
  end

  def test_a_tag_with_no_registered_selector_is_plain_html
    tags = tags_of(analyze(AnalysisPage))

    assert_equal %w[boto-cart boto-missing boto-cart], tags.map(&:name)
    assert_equal [nil, nil, nil], tags.map(&:child)
    assert_equal [nil, nil, nil], tags.map(&:slot)
  end

  def test_a_registered_selector_gets_its_class_and_slots_in_document_order
    carts = tags_of(analyze(AnalysisPage, registry: cart_registry)).select { _1.name == "boto-cart" }

    assert_equal [AnalysisCart, AnalysisCart], carts.map(&:child)
    assert_equal [0, 1], carts.map(&:slot)
  end

  def test_a_component_without_content_refuses_a_tag_with_content
    error = assert_raises(Error) { analyze(AnalysisOpenChild, registry: cart_registry) }

    assert_includes error.message, "analysis_open_child.html.erb:1:"
    assert_includes error.message, "<boto-cart> has no <%= content %>"
  end

  def test_the_css_scope_is_given_by_the_caller
    assert_equal "data-s1", analyze(AnalysisRoot, scope: "data-s1").scope
    assert_nil analyze(AnalysisRoot).scope
  end

  def test_a_template_with_accents_is_read_as_utf8_whatever_the_locale_is
    with_default_external(Encoding::US_ASCII) do
      result = analyze(AnalysisAccents)

      assert_includes result.tree.first.pieces.grep(String).join, "Atenção, ação"
      assert_equal %w[h1], result.handlers.keys
    end
  end

  def with_default_external(encoding)
    previous = Encoding.default_external
    quietly { Encoding.default_external = encoding }
    yield
  ensure
    quietly { Encoding.default_external = previous } if previous
  end

  # Setting the default encoding warns under -w; the test sets it on purpose.
  def quietly
    verbose, $VERBOSE = $VERBOSE, nil
    yield
  ensure
    $VERBOSE = verbose
  end
end
