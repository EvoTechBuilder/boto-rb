# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "support/app_fixtures"
require "support/app_helpers"

module Boto
  class AppQueryLimitTest < Minitest::Test
    include AppHelpers

    def test_too_many_query_params_return_400_json
      query = Array.new(5000) { |index| "p#{index}=1" }.join("&")
      assert_invalid_query(query)
    end

    def test_invalid_percent_encoding_returns_400_json
      assert_invalid_query("amount=%ZZ")
    end

    def test_query_over_the_bytesize_limit_returns_400_json
      assert_invalid_query("amount=#{'x' * 5_000_000}")
    end

    def test_query_within_the_limits_is_served
      res = request_for(namespace: AppTestCatalog).get("/prices", "QUERY_STRING" => "amount=12.50")

      assert_equal 200, res.status
    end

    private

    def assert_invalid_query(query)
      res = request_for(namespace: AppTestCatalog).get("/prices", "QUERY_STRING" => query)

      assert_equal 400, res.status
      assert_equal PROBLEM_TYPE, res.content_type
      assert_includes res.body, "invalid query string"
    end
  end
end
