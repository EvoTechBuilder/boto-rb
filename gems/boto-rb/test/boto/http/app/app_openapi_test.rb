# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"
require "support/app_fixtures"
require "support/app_helpers"

module Boto
  class AppOpenAPITest < Minitest::Test
    include AppHelpers

    def test_app_title_is_namespace_name
      assert_equal "AppTestSchemas", app(namespace: AppTestSchemas).title
      assert_predicate app(namespace: AppTestSchemas).title, :frozen?
    end

    def test_development_serves_openapi_document
      res = request_for(env_name: "development").get("/openapi.json")
      assert_equal 200, res.status
      assert_equal JSON_TYPE, res.headers["content-type"]
      document = json(res.body)
      assert_equal "3.1.0", document["openapi"]
      assert_includes document["paths"].keys, "/users/{id}"
    end

    def test_development_head_openapi_has_empty_body
      res = request_for(env_name: "development").request("HEAD", "/openapi.json")
      assert_equal 200, res.status
      assert_equal JSON_TYPE, res.headers["content-type"]
      assert_equal "", res.body
    end

    # Not a route, so it falls through to the normal unmatched handling.
    def test_development_post_openapi_is_404
      res = request_for(env_name: "development").post("/openapi.json")
      assert_equal 404, res.status
      assert_equal PROBLEM_TYPE, res.headers["content-type"]
    end

    def test_production_openapi_is_404
      res = request_for(env_name: "production").get("/openapi.json")
      assert_equal 404, res.status
      assert_equal PROBLEM_TYPE, res.headers["content-type"]
    end

    def test_user_endpoint_on_openapi_path_wins_over_generated_document
      res = request_for(namespace: AppTestCustomDoc, env_name: "development").get("/openapi.json")
      assert_equal 200, res.status
      assert_equal({ "custom" => true }, json(res.body))
    end

    def test_openapi_document_is_generated_once
      application = app(env_name: "development")
      env = Rack::MockRequest.env_for("/openapi.json")
      first_body = application.call(env)[2]
      second_body = application.call(env)[2]
      assert_same first_body[0], second_body[0]
    end

    def test_openapi_without_script_name_has_no_servers
      document = json(openapi_body(nil))
      refute_includes document.keys, "servers"
    end

    def test_openapi_with_empty_script_name_has_no_servers
      document = json(openapi_body(""))
      refute_includes document.keys, "servers"
    end

    def test_openapi_with_script_name_points_servers_at_the_prefix
      document = json(openapi_body("/catalogo"))
      assert_equal [{ "url" => "/catalogo" }], document["servers"]
      assert_equal json(openapi_body(nil))["paths"], document["paths"]
    end

    def test_openapi_with_same_script_name_reuses_the_body
      application = app(env_name: "development")
      first_body = application.call(openapi_env("/catalogo"))[2]
      second_body = application.call(openapi_env("/catalogo"))[2]
      assert_same first_body[0], second_body[0]
    end
  end
end
