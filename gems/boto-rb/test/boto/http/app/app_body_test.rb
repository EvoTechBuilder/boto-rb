# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"
require "support/app_fixtures"
require "support/app_helpers"

module Boto
  class AppBodyTest < Minitest::Test
    include AppHelpers

    def test_body_is_coerced_and_returned_serialized_without_hidden_fields
      res = post_json("/users", { name: "Ana" }, namespace: AppTestSchemas)
      assert_equal 201, res.status
      assert_equal({ "id" => 1, "name" => "Ana" }, json(res.body))
      refute_includes res.body, "password_hash"
      refute_includes res.body, "secret"
    end

    def test_invalid_body_returns_422_with_paths
      res = post_json("/users", { name: "", address: { zip: "x" } }, namespace: AppTestSchemas)
      assert_equal 422, res.status
      params = json(res.body)["errors"].map { |error| error["param"] }
      assert_equal %w[name address.zip], params
    end

    def test_malformed_body_returns_400
      res = request_for(namespace: AppTestSchemas).post("/users", input: "{", "CONTENT_TYPE" => JSON_TYPE)
      assert_equal 400, res.status
    end

    def test_empty_object_body_returns_required_error
      res = post_json("/users", {}, namespace: AppTestSchemas)
      assert_equal 422, res.status
      assert_equal [{ "param" => "name", "message" => "is required" }], json(res.body)["errors"]
    end

    def test_query_param_works_alongside_body
      res = request_for(namespace: AppTestSchemas).post(
        "/users?notify=true", input: JSON.generate({ name: "Ana" }), "CONTENT_TYPE" => JSON_TYPE
      )
      assert_equal 201, res.status
      assert_equal({ "id" => 1, "name" => "Ana" }, json(res.body))
    end

    def test_list_return_serializes_each_item
      res = request_for(namespace: AppTestSchemas).get("/users")
      assert_equal 200, res.status
      assert_equal [{ "id" => 1, "name" => "Ana" }, { "id" => 2, "name" => "Bia" }], json(res.body)
      refute_includes res.body, "password_hash"
    end

    def test_return_missing_required_field_is_500_and_logged
      res = request_for(namespace: AppTestSchemas).get("/broken")
      assert_equal 500, res.status
      refute_includes res.body, "OutputError"
      assert_includes @error_output.string, "OutputError"
    end
  end
end
