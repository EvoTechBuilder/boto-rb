# frozen_string_literal: true

require "test_helper"
require "support/templates/renderer_cart"
require "support/templates/renderer_page"
require "support/templates/renderer_badge"
require "support/templates/writer_events"
require "support/templates/writer_server_handler"
require "support/templates/writer_live_page"
require "support/templates/writer_unbound_page"
require "support/templates/scoped_badge"
require "support/templates/renderer_helper"
require "support/templates/content_card"
require "support/templates/content_page"

class ModuleWriterTest < Minitest::Test
  ModuleWriter = Boto::Web::Compiler::ModuleWriter
  Error = Boto::Web::Compiler::Error
  REGISTRY = Boto::Web::Registry.new(components: [RendererBadge])
  CONTENT_REGISTRY = Boto::Web::Registry.new(components: [ContentCard])

  def setup
    @source = ModuleWriter.new(RendererCart).source
  end

  def test_the_module_exports_its_parts
    %w[render handlers computeds blocks deps types live].each do |name|
      assert_includes @source, "export const #{name} = "
    end
    assert_includes @source,
                    %(import { esc, attr, boolAttr, classAttr, styleAttr, localsAttr } from "../template/html.js";)
  end

  def test_the_imports_are_relative_so_the_app_can_be_mounted_under_a_prefix
    refute_includes @source, %("/boto-web/)
  end

  def test_a_view_param_is_read_by_the_template_and_typed_in_the_module
    source = ModuleWriter.new(WriterParamPage).source
    types = JSON.parse(source[/export const types = (.*);$/, 1])

    assert_equal ModuleWriter::TypeShape.describe(:integer), types.fetch("id")
    assert_includes source, %(<p>${esc($.id)}</p>)
  end

  def test_live_is_true_only_for_a_view_that_subscribes
    assert_includes @source, "export const live = false;"
    assert_includes ModuleWriter.new(WriterLivePage).source, "export const live = true;"
  end

  def test_the_module_never_evaluates_code_from_strings
    refute_match(/\beval\b/, @source)
    refute_includes @source, "Function("
  end

  def test_actions_send_their_keywords_and_assignments_run_in_the_browser
    assert_includes @source, %(h1: { assign: ($, event, L) => { $.open = !R.t($.open); } },)
    assert_includes @source,
                    %(h2: { action: "remove", args: ($, event, L) => { const { i } = L; return ({"index": i}); } },)
    assert_includes @source, %(h3: { action: "apply_coupon", args: ($, event, L) => { return ({}); } },)
  end

  def test_the_server_block_is_an_empty_tag_and_its_deps_are_listed
    assert_includes @source,
                    %(<boto-block data-block="b1" data-deps="items coupon" style="display:contents"></boto-block>)
    assert_includes @source, %(export const blocks = {"b1":["items","coupon"]};)
  end

  def test_deps_hold_every_name_read_once
    assert_includes @source, %(export const deps = ["open","items","coupon","error","link","total"];)
  end

  def test_types_describe_states_as_the_runtime_converts_them
    assert_includes @source, %(export const types = {"open":"boolean",)
    assert_includes @source, %("items":{"list":{"schema":{"id":"integer","name":"string","price":"decimal"}}})
  end

  def test_computeds_compile_to_getters_of_the_scope
    assert_includes @source, "export const computeds = { total: ($) => D.sum(R.map($.items, (x) => x.price)) };"
  end

  def test_an_event_value_is_assigned_and_the_event_goes_whole_to_an_action
    source = ModuleWriter.new(WriterEvents).source

    assert_includes source, "h1: { assign: ($, event, L) => { $.query = event.value; } },"
    assert_includes source, %(h2: { action: "search", args: ($, event, L) => { return event; } },)
  end

  def test_an_assignment_only_the_server_can_compute_is_an_error
    error = assert_raises(Error) { ModuleWriter.new(WriterServerHandler).source }

    assert_includes error.message, "Time.now.to_s"
  end

  def test_a_child_is_an_empty_element_with_its_path_and_events
    source = ModuleWriter.new(RendererPage, registry: REGISTRY).source

    assert_includes source,
                    %(<boto-badge data-component="RendererBadge" data-path="boto-badge:0" data-on="checked_out:h1"${attr("data-inputs", JSON.stringify({ "count": dehydrate("integer", ($.items.length)) }))}></boto-badge>)
    assert_includes source,
                    %(<boto-badge data-component="RendererBadge" data-path="boto-badge:1"${attr("data-inputs", JSON.stringify({ "count": dehydrate("integer", (2)) }))}></boto-badge>)
  end

  def test_a_child_writes_its_inputs_as_the_server_does
    source = ModuleWriter.new(RendererPage, registry: REGISTRY).source

    assert_includes source, %(import { dehydrate } from "../template/hydrate.js";)
    assert_includes source, %(JSON.stringify({ "count": dehydrate("integer", (2)) }))
  end

  def test_a_child_input_the_parent_does_not_pass_is_null
    source = ModuleWriter.new(WriterUnboundPage, registry: REGISTRY).source

    assert_includes source, %(JSON.stringify({ "count": null }))
  end

  def test_a_component_with_css_puts_its_scope_first_on_every_tag
    source = ModuleWriter.new(ScopedBadge, scope: "data-sab12cd34").source

    assert_includes source, "<span data-sab12cd34"
  end

  def test_a_client_helper_is_a_const_of_the_module_that_the_template_calls
    helpers = Boto::Web::ProjectHelpers.new([RendererClientShout]).client_helpers
    source = ModuleWriter.new(RendererHelper, client_helpers: helpers).source

    assert_includes source, %(const P = Object.freeze({ shout: (text) => `${R.str(text)}!` });)
    assert_includes source, "${esc(P.shout($.word))}"
  end

  def test_a_helper_that_is_not_a_client_one_stays_on_the_server
    source = ModuleWriter.new(RendererHelper).source

    refute_includes source, "P.shout"
    assert_includes source, %(data-block="b1")
  end

  def test_the_parent_writes_its_content_inside_the_child_tag_in_its_scope
    source = ModuleWriter.new(ContentPage, registry: CONTENT_REGISTRY).source

    assert_includes source,
                    %(<boto-card data-component="ContentCard" data-path="boto-card:0"${attr("data-inputs", JSON.stringify({ "title": dehydrate("string", ("Pedido")) }))}><boto-content><p>${esc($.note)}</p><button data-on="click:h1">Fechar</button></boto-content></boto-card>)
  end

  def test_the_child_writes_an_empty_content_that_the_browser_keeps
    source = ModuleWriter.new(ContentCard).source

    assert_includes source, "<boto-content></boto-content>"
    refute_includes source, "${content"
  end

  def test_a_node_the_writer_does_not_know_is_an_error
    error = assert_raises(Error) { ModuleWriter::TemplateJs.new(Struct.new(:blocks, :tree).new([], [Object.new]), nil).call }

    assert_includes error.message, "no browser code for Object"
  end
end
