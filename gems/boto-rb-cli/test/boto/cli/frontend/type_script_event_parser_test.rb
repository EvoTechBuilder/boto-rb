# frozen_string_literal: true

require "test_helper"

class TypeScriptEventParserTest < Minitest::Test
  def source = Boto::CLI::Frontend::TypeScriptEventParser::SOURCE

  def test_exports_the_parser_and_ignores_a_leading_bom
    assert_includes source, "export function createEventParser("
    assert_includes source, "const BOM = \"\\uFEFF\";"
  end

  def test_the_events_reader_carries_the_parser
    assert_includes Boto::CLI::Frontend::TypeScriptEvents.new.source, source
  end
end
