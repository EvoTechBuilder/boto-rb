# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"

module AppFallbackShop
  module Items
    class Index < Boto::Endpoint
      get "/items"
      def call = { source: "endpoint" }
    end
  end
end

module AppFallbackPlugins
  # Global: runs before the routing and so before the fallback.
  class GlobalMark < Boto::Plugin
    scope :global

    def call(env, app)
      env["x.global"] = true
      app.call(env)
    end
  end

  # Endpoint scope (the default): must never run for a request that reaches the fallback.
  class EndpointMark < Boto::Plugin
    def call(env, app)
      env["x.endpoint"] = true
      app.call(env)
    end
  end
end

class AppFallbackTest < Minitest::Test
  FALLBACK_HEADERS = { "content-type" => "text/plain" }.freeze

  def setup
    @error_output = StringIO.new
    @fallback_calls = []
  end

  def fallback
    calls = @fallback_calls
    lambda do |env|
      calls << env["PATH_INFO"]
      [200, FALLBACK_HEADERS, ["fallback global=#{env["x.global"].inspect} endpoint=#{env["x.endpoint"].inspect}"]]
    end
  end

  def app(plugins: [], fallback: self.fallback)
    instances = plugins.map { |klass| klass.new(env_name: "production") }
    Boto::App.new(namespace: AppFallbackShop, plugins: instances, env_name: "production",
                  error_output: @error_output, fallback: fallback)
  end

  def get(application, path, method: :get)
    Rack::MockRequest.new(application).request(method.to_s.upcase, path)
  end

  def test_get_without_route_goes_to_the_fallback
    res = get(app, "/unknown/page")

    assert_equal 200, res.status
    assert_equal ["/unknown/page"], @fallback_calls
    assert_match(/fallback/, res.body)
  end

  def test_existing_route_does_not_reach_the_fallback
    res = get(app, "/items")

    assert_equal 200, res.status
    assert_equal({ "source" => "endpoint" }, JSON.parse(res.body))
    assert_empty @fallback_calls
  end

  def test_path_with_another_verb_stays_405_and_skips_the_fallback
    res = get(app, "/items", method: :post)

    assert_equal 405, res.status
    assert_empty @fallback_calls
  end

  def test_global_plugin_runs_before_the_fallback
    res = get(app(plugins: [AppFallbackPlugins::GlobalMark]), "/unknown")

    assert_match(/global=true/, res.body)
  end

  def test_endpoint_plugin_does_not_run_for_the_fallback
    res = get(app(plugins: [AppFallbackPlugins::EndpointMark]), "/unknown")

    assert_match(/endpoint=nil/, res.body)
  end

  def test_without_fallback_the_request_is_404_as_before
    res = get(app(fallback: nil), "/unknown")

    assert_equal 404, res.status
    assert_equal "application/problem+json", res.content_type
  end

  def test_error_raised_by_the_fallback_becomes_the_json_error_response
    broken = ->(_env) { raise "disk gone" }
    res = get(app(fallback: broken), "/unknown")

    assert_equal 500, res.status
    assert_equal "application/problem+json", res.content_type
    assert_match(/disk gone/, @error_output.string)
  end

  def test_boto_error_raised_by_the_fallback_keeps_its_status
    refusing = ->(_env) { raise Boto::Error::Forbidden.new }
    res = get(app(fallback: refusing), "/unknown")

    assert_equal 403, res.status
    assert_equal "application/problem+json", res.content_type
  end
end
