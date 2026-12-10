# frozen_string_literal: true

require "test_helper"

class TicketsSecurityTest < Minitest::Test
  def test_health_probes_ignore_wrong_token
    %w[/health/live /health/ready].each do |path|
      response = Rack::MockRequest.new(APP).get(path, "HTTP_AUTHORIZATION" => "Bearer wrong")
      assert_equal 200, response.status, path
    end
  end

  def test_a_request_without_token_is_401
    assert_equal 401, http(:get, "/tickets").status
  end

  def test_a_token_signed_with_another_secret_is_401
    response = http(:get, "/tickets", token: token_signed_with("another-secret-0123456789abcdef-0123456789"))

    assert_equal 401, response.status
  end

  def test_an_expired_token_is_401
    assert_equal 401, http(:get, "/tickets", token: expired_token).status
  end

  def test_the_docs_are_public_and_tell_the_demo_logins
    document = json(http(:get, "/openapi.json"))

    assert_includes document["info"]["description"], "customer@helpdesk.example"
    assert_equal 200, http(:get, "/docs").status
  end
end
