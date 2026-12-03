# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"
require "support/app_fixtures"
require "support/app_helpers"

module Boto
  class AppErrorsTest < Minitest::Test
    include AppHelpers

    def test_unexpected_error_in_production_hides_message
      res = request_for.get("/boom")
      assert_equal 500, res.status
      refute_includes res.body, "kaboom"
      assert_includes @error_output.string, "RuntimeError: kaboom"
    end

    # NotImplementedError is a ScriptError, not a StandardError; a generated endpoint still raises it.
    def test_not_implemented_endpoint_is_500_not_a_crash
      res = request_for(env_name: "development").get("/todo")
      assert_equal 500, res.status
      assert_includes res.body, "NotImplementedError: AppTestShop::Todo#call"
    end

    def test_unexpected_error_in_development_shows_message
      res = request_for(env_name: "development").get("/boom")
      assert_equal 500, res.status
      assert_includes res.body, "kaboom"
    end

    def test_head_on_error_has_empty_body
      res = request_for.request("HEAD", "/boom")
      assert_equal 500, res.status
      assert_equal "", res.body
    end

    def test_path_param_not_declared_raises_boot_error
      error = assert_raises(Boto::App::BootError) { app(namespace: AppTestUndeclared) }
      assert_includes error.message, ":id"
    end

    def test_duplicate_route_raises_boot_error
      error = assert_raises(Boto::App::BootError) { app(namespace: AppTestDuplicate) }
      assert_includes error.message, "AppTestDuplicate::Second"
    end

    def test_body_with_param_body_raises_boot_error
      error = assert_raises(Boto::App::BootError) { app(namespace: AppTestBodyConflict) }
      assert_includes error.message, "AppTestBodyConflict::Create"
      assert_includes error.message, "param :body conflicts"
    end
  end
end
