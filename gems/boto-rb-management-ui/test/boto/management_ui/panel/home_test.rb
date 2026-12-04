# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock_request"

module Boto
  module ManagementUi
    class HomeTest < Minitest::Test
      def test_get_and_head_on_the_exact_root_are_home_requests
        assert Panel::Home.request?(Rack::MockRequest.env_for("/"))
        assert Panel::Home.request?(Rack::MockRequest.env_for("/", method: "HEAD"))
      end

      def test_post_root_and_other_paths_are_not_home_requests
        refute Panel::Home.request?(Rack::MockRequest.env_for("/", method: "POST"))
        refute Panel::Home.request?(Rack::MockRequest.env_for("/x"))
      end

      def test_document_has_the_panel_link_when_the_panel_is_on
        assert_equal({ status: "up", panel: "http://gw.example/_boto" },
                     home(panel: true).document("http://gw.example"))
      end

      def test_document_has_no_panel_key_when_the_panel_is_off
        assert_equal({ status: "up" }, home(panel: false).document("http://gw.example"))
      end

      def test_call_answers_json_with_the_request_base_url
        status, headers, body = home(panel: true).call(Rack::MockRequest.env_for("http://gw.example/"))

        assert_equal 200, status
        assert_equal "application/json; charset=utf-8", headers["content-type"]
        assert_equal({ "status" => "up", "panel" => "http://gw.example/_boto" }, JSON.parse(body.first))
      end

      def test_forwarded_https_is_the_scheme_of_the_panel_link
        env = Rack::MockRequest.env_for("http://gw.example/", "HTTP_X_FORWARDED_PROTO" => "https",
                                                              "HTTP_HOST" => "gw.example")

        assert_equal "https://gw.example/_boto", JSON.parse(home(panel: true).call(env)[2].first)["panel"]
      end

      private

      def home(panel:) = Panel::Home.new(panel: panel)
    end
  end
end
