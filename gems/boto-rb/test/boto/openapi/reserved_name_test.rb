# frozen_string_literal: true

require "test_helper"
require "json"
require "support/openapi_fixtures"

class Boto::OpenAPIReservedNameTest < Minitest::Test
  def test_user_schema_named_problem_is_rejected
    app = Boto::App.new(namespace: OpenAPITestReserved, error_output: StringIO.new)
    error = assert_raises(ArgumentError) { Boto::OpenAPI.generate(app, title: "x", version: "1") }
    assert_includes error.message, "reserved"
  end
end
