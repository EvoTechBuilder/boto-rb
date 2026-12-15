# frozen_string_literal: true

require_relative "../test_helper"
require "json"
require_relative "../../allocations"

# The web scenarios' apps, in-process: the page lists the 50 products, and the action answers the new count.
class BenchWebAppsTest < Minitest::Test
  LOADED = {}

  def setup
    skip "boto-rb-web não disponível" unless BenchScenarios.web_available?
  end

  def test_web_page_lists_fifty_products
    status, type, text = call("web_page", BenchScenarios.request_for("web_page"))

    assert_equal 200, status
    assert_match %r{text/html}, type
    assert_equal 50, text.scan("<li>").size
    assert_includes text, "Produto 50"
  end

  def test_web_layout_renders_the_component_inside_the_layout
    skip "component tags não disponíveis" unless BenchScenarios.layout_components_available?
    status, type, text = call("web_layout", BenchScenarios.request_for("web_layout"))

    assert_equal 200, status
    assert_match %r{text/html}, type
    assert_equal 50, text.scan("<li>").size
    assert_includes text, %(data-component="BenchWebLayout::Components::Counter")
  end

  def test_web_action_answers_the_count_of_the_snapshot_in_the_page
    _status, _type, page = call("web_page", BenchScenarios.request_for("web_page"))
    request = BenchScenarios.request_for("web_action", page: page)
    status, type, text = call("web_action", request)

    assert_equal 200, status
    assert_match %r{application/json}, type
    assert_equal({ "count" => 1 }, JSON.parse(text).fetch("states"))
  end

  private

  def app(scenario) = LOADED[scenario] ||= Rack::Builder.parse_file(BenchScenarios.app_path("boto", scenario))

  def call(scenario, request)
    env = Rack::MockRequest.env_for(request.path,
                                    request.rack_env.merge(method: request.verb, input: request.body.to_s))
    status, headers, body = app(scenario).call(env)
    [status, headers["content-type"], BenchAllocations.read_body([status, headers, body])]
  end
end
