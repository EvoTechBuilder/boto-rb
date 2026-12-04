# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock_request"

module Boto
  module Gateway
    class HomeTest < Minitest::Test
      def test_get_and_head_on_the_exact_root_are_home_requests
        assert Home.request?(Rack::MockRequest.env_for("/"))
        assert Home.request?(Rack::MockRequest.env_for("/", method: "HEAD"))
      end

      def test_post_root_and_other_paths_are_not_home_requests
        refute Home.request?(Rack::MockRequest.env_for("/", method: "POST"))
        refute Home.request?(Rack::MockRequest.env_for("/x"))
      end

      def test_document_has_the_panel_link_when_the_management_url_is_set
        assert_equal({ status: "up", panel: "http://127.0.0.1:3900" },
                     Home.new(management_url: "http://127.0.0.1:3900").document)
      end

      def test_document_has_no_panel_key_without_the_management_url
        assert_equal({ status: "up" }, Home.new(management_url: nil).document)
        assert_equal({ status: "up" }, Home.new(management_url: "").document)
      end

      def test_call_answers_json_with_the_status_and_no_store
        status, headers, body = Home.new(management_url: "http://127.0.0.1:3900").call(Rack::MockRequest.env_for("/"))

        assert_equal 200, status
        assert_equal "application/json; charset=utf-8", headers["content-type"]
        assert_equal "no-store", headers["cache-control"]
        assert_equal({ "status" => "up", "panel" => "http://127.0.0.1:3900" }, JSON.parse(body.first))
      end
    end
  end
end
