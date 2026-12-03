# frozen_string_literal: true

require "json"
require "rack/mock"
require "stringio"
require "test_helper"

module Boto
  module AppHelpers
    JSON_TYPE = "application/json"
    PROBLEM_TYPE = "application/problem+json"

    def setup
      @error_output = StringIO.new
    end

    def app(namespace: AppTestShop, env_name: "production")
      Boto::App.new(namespace: namespace, env_name: env_name, error_output: @error_output)
    end

    def request_for(namespace: AppTestShop, env_name: "production")
      Rack::MockRequest.new(app(namespace: namespace, env_name: env_name))
    end

    def json(body)
      JSON.parse(body)
    end

    def query_json(path, body, namespace: AppTestQuery)
      request_for(namespace: namespace).request("QUERY", path, input: JSON.generate(body), "CONTENT_TYPE" => JSON_TYPE)
    end

    def openapi_env(script_name = nil)
      return Rack::MockRequest.env_for("/openapi.json") if script_name.nil?

      Rack::MockRequest.env_for("/openapi.json", "SCRIPT_NAME" => script_name)
    end

    def openapi_body(script_name)
      app(env_name: "development").call(openapi_env(script_name))[2].first
    end

    def post_json(path, body, namespace: AppTestShop)
      request_for(namespace: namespace).post(path, input: JSON.generate(body), "CONTENT_TYPE" => JSON_TYPE)
    end
  end
end
