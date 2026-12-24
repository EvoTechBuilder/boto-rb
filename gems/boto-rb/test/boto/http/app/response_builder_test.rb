# frozen_string_literal: true

require "test_helper"
require "json"

module ResponseBuilderFakes
  Endpoint = Struct.new(:name)
  Failure = Struct.new(:code, :message)
end

class Boto::AppResponseBuilderTest < Minitest::Test
  def test_nil_result_is_no_content
    assert_equal [204, {}, []], build_response(nil)
  end

  def test_plain_value_is_serialized_as_json
    status, headers, body = build_response({ ok: true })

    assert_equal 200, status
    assert_equal "application/json", headers["content-type"]
    assert_equal ['{"ok":true}'], body
  end

  def test_failure_with_not_found_code_is_404
    failure = ResponseBuilderFakes::Failure.new(:not_found, "missing")
    status, headers, body = Boto::App::ResponseBuilder.failure_response(failure)

    assert_equal 404, status
    assert_equal "application/problem+json", headers["content-type"]
    assert_equal({ "code" => "not_found", "detail" => "missing" }, JSON.parse(body.first).slice("code", "detail"))
  end

  def test_failure_with_unknown_code_is_422
    status, = Boto::App::ResponseBuilder.failure_response(ResponseBuilderFakes::Failure.new(:whatever, "bad"))

    assert_equal 422, status
  end

  def test_hash_for_a_list_endpoint_raises_output_error
    entry = build_entry(return_schema: Object.new, returns_list: true)

    error = assert_raises(Boto::Schema::OutputError) do
      Boto::App::ResponseBuilder.success_response(entry, { a: 1 })
    end
    assert_equal "Orders::List must return a list", error.message
  end

  private

  def build_response(result)
    Boto::App::ResponseBuilder.success_response(build_entry, result)
  end

  def build_entry(return_schema: nil, returns_list: false)
    Boto::App::Entry.new(
      endpoint: ResponseBuilderFakes::Endpoint.new("Orders::List"), status: 200, needs_input: false,
      needs_query: false, body_schema: nil, return_schema: return_schema, returns_list: returns_list,
      handler: nil, deprecation: nil, form_files: nil, route: nil, guard: nil, events: nil, view: nil,
      form_body: false, socket: nil
    )
  end
end
