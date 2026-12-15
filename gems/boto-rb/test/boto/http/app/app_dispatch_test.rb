# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"
require "support/app_fixtures"
require "support/app_helpers"

module Boto
  class AppDispatchTest < Minitest::Test
    include AppHelpers

    def test_uuid_path_param_is_normalized_before_call
      res = request_for(namespace: AppTestCatalog).get("/products/123E4567-E89B-12D3-A456-426614174000")
      assert_equal 200, res.status
      assert_equal({ "id" => "123e4567-e89b-12d3-a456-426614174000" }, json(res.body))
    end

    def test_invalid_uuid_path_param_returns_422
      res = request_for(namespace: AppTestCatalog).get("/products/abc")
      assert_equal 422, res.status
      assert_equal [{ "param" => "id", "message" => "must be a UUID" }], json(res.body)["errors"]
    end

    def test_big_decimal_query_param_reaches_call_as_decimal
      res = request_for(namespace: AppTestCatalog).get("/prices?amount=12.50")
      assert_equal 200, res.status
      assert_equal({ "amount" => "12.5" }, json(res.body))
    end

    def test_invalid_big_decimal_query_param_returns_422
      res = request_for(namespace: AppTestCatalog).get("/prices?amount=1e3")
      assert_equal 422, res.status
      assert_equal [{ "param" => "amount", "message" => "must be a decimal" }], json(res.body)["errors"]
    end

    def test_json_body_param_accepts_object_and_array
      assert_equal "Hash", json(post_json("/documents", { meta: { a: 1 } }, namespace: AppTestCatalog).body)["kind"]
      assert_equal "Array", json(post_json("/documents", { meta: [1] }, namespace: AppTestCatalog).body)["kind"]
    end

    def test_json_body_param_rejects_scalars_with_422
      res = post_json("/documents", { meta: "text" }, namespace: AppTestCatalog)
      assert_equal 422, res.status
      assert_equal [{ "param" => "meta", "message" => "must be a JSON object or array" }], json(res.body)["errors"]
    end

    def test_discovers_endpoints_in_namespace
      names = app.endpoints.map(&:name)
      assert_equal %w[AppTestShop::Boom AppTestShop::Search AppTestShop::Todo AppTestShop::Users::Create
                      AppTestShop::Users::Destroy AppTestShop::Users::Show], names
    end

    def test_get_with_path_param_returns_json
      res = request_for.get("/users/7")
      assert_equal 200, res.status
      assert_equal JSON_TYPE, res.headers["content-type"]
      assert_equal({ "id" => 7 }, json(res.body))
    end

    def test_error_from_endpoint_returns_problem_json
      res = request_for.get("/users/404")
      assert_equal 404, res.status
      assert_equal PROBLEM_TYPE, res.headers["content-type"]
    end

    def test_invalid_path_param_returns_422_with_errors
      res = request_for.get("/users/abc")
      assert_equal 422, res.status
      assert_equal [{ "param" => "id", "message" => "must be an Integer" }], json(res.body)["errors"]
    end

    def test_post_with_json_body_returns_created
      res = post_json("/users", { name: "Ana" })
      assert_equal 201, res.status
      assert_equal({ "name" => "Ana", "admin" => false }, json(res.body))
    end

    def test_post_without_required_param_returns_422
      res = post_json("/users", {})
      assert_equal 422, res.status
      assert_equal [{ "param" => "name", "message" => "is required" }], json(res.body)["errors"]
    end

    def test_post_with_invalid_json_returns_400
      res = request_for.post("/users", input: "{", "CONTENT_TYPE" => JSON_TYPE)
      assert_equal 400, res.status
    end

    def test_query_params_are_parsed_and_undeclared_ones_ignored
      res = request_for.get("/search?q=x&page=2&other=1")
      assert_equal({ "q" => "x", "page" => 2 }, json(res.body))
    end

    def test_default_applies_when_query_param_is_missing
      res = request_for.get("/search?q=x")
      assert_equal({ "q" => "x", "page" => 1 }, json(res.body))
    end

    def test_nil_result_returns_no_content_with_empty_body
      res = request_for.delete("/users/1")
      assert_equal 204, res.status
      assert_equal "", res.body
    end

    def test_unknown_path_returns_404
      res = request_for.get("/nope")
      assert_equal 404, res.status
      assert_equal PROBLEM_TYPE, res.headers["content-type"]
    end

    def test_wrong_verb_returns_405_with_allow_header
      res = request_for.put("/users/1")
      assert_equal 405, res.status
      assert_equal "DELETE, GET, HEAD", res.headers["allow"]
    end

    def test_head_returns_status_and_headers_with_empty_body
      res = request_for.request("HEAD", "/users/7")
      assert_equal 200, res.status
      assert_equal JSON_TYPE, res.headers["content-type"]
      assert_equal "", res.body
    end

    def test_query_with_json_body_returns_serialized_list
      res = query_json("/users/search", { name: "ana" })
      assert_equal 200, res.status
      assert_equal [{ "id" => 1, "name" => "ana" }], json(res.body)
    end

    def test_query_with_invalid_body_returns_422_with_name_param
      res = query_json("/users/search", { name: "" })
      assert_equal 422, res.status
      assert_equal "name", json(res.body)["errors"].first["param"]
    end

    def test_head_on_query_only_path_returns_405_listing_query
      res = request_for(namespace: AppTestQuery).request("HEAD", "/users/search")
      assert_equal 405, res.status
      allowed = res.headers["allow"].split(", ")
      assert_includes allowed, "QUERY"
      refute_includes allowed, "HEAD"
    end

    def test_get_and_query_on_same_path_dispatch_to_their_own_endpoint
      get_res = request_for(namespace: AppTestQuery).get("/items")
      query_res = request_for(namespace: AppTestQuery).request("QUERY", "/items", input: "",
                                                                                  "CONTENT_TYPE" => JSON_TYPE)
      assert_equal({ "source" => "get" }, json(get_res.body))
      assert_equal({ "source" => "query" }, json(query_res.body))
    end
  end
end
