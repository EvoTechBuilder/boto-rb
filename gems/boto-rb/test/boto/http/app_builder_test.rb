# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"

# A fake app extension: it adds an endpoint outside the namespace, raw routes, and a POST that runs the entry.
module BuilderTestExtra
  class Page < Boto::Endpoint
    get "/extra"

    def call = { ok: true }
  end

  class Html < Boto::Endpoint
    get "/html"

    def call = Boto::App::RackResponse.new(status: 201, headers: { "content-type" => "text/html" }, body: ["<p>hi</p>"])
  end
end

module BuilderTestProject
  class Orders < Boto::Endpoint
    get "/orders"

    def call = { list: [] }
  end
end

# Declares /orders a second time: the router would refuse it, so the builder must name both classes.
module BuilderTestClash
  class Orders < Boto::Endpoint
    get "/orders"

    def call = { clash: true }
  end
end

class Boto::App::BuilderTest < Minitest::Test
  EXTENSION = lambda do |builder|
    entry = builder.endpoint(BuilderTestExtra::Page)
    builder.raw("GET", "/raw/:name", ->(env) { [200, { "content-type" => "text/plain" }, [env[Boto::App::PATH_PARAMS_KEY][:name]]] })
    builder.raw("POST", "/run", ->(env) { builder.run(entry, {}, env) })
    builder.endpoint(BuilderTestExtra::Html)
  end

  def test_extension_endpoint_is_routed_but_not_listed
    app = build_app(extensions: [EXTENSION])

    assert_equal [BuilderTestProject::Orders], app.endpoints
    assert_equal({ "ok" => true }, json(app, "GET", "/extra"))
  end

  def test_raw_route_gets_its_path_params
    app = build_app(extensions: [EXTENSION])

    assert_equal "abc", Rack::MockRequest.new(app).get("/raw/abc").body
  end

  def test_run_executes_an_extension_entry_for_a_request
    app = build_app(extensions: [EXTENSION])

    assert_equal({ "ok" => true }, json(app, "POST", "/run"))
  end

  def test_rack_response_is_passed_through_as_is
    app = build_app(extensions: [EXTENSION])
    response = Rack::MockRequest.new(app).get("/html")

    assert_equal 201, response.status
    assert_equal "<p>hi</p>", response.body
  end

  def test_conflicting_route_names_both_classes_and_files
    error = assert_raises(Boto::App::BootError) do
      build_app(extensions: [->(builder) { builder.endpoint(BuilderTestClash::Orders) }], namespace: BuilderTestProject)
    end

    assert_includes error.message, "BuilderTestClash::Orders"
    assert_includes error.message, "BuilderTestProject::Orders"
    assert_includes error.message, __FILE__
  end

  def test_unrouted_entry_runs_through_run_without_a_route_of_its_own
    extension = lambda do |builder|
      entry = builder.unrouted_entry(BuilderTestExtra::Page, ["GET", "/unrouted"])
      builder.raw("POST", "/run-unrouted", ->(env) { builder.run(entry, {}, env) })
    end
    app = build_app(extensions: [extension])

    assert_equal({ "ok" => true }, json(app, "POST", "/run-unrouted"))
    assert_equal 404, Rack::MockRequest.new(app).get("/extra").status
  end

  def test_without_extensions_the_app_is_unchanged
    app = build_app(extensions: [])

    assert_equal [BuilderTestProject::Orders], app.endpoints
    assert_equal 404, Rack::MockRequest.new(app).get("/extra").status
  end

  def test_an_extension_reads_the_project_layout_the_app_was_built_with
    layout = Boto::ProjectLayout.new(Boto::Project.new(name: "pedidos", template: :webapi, refs: [], line: 1),
                                     dir: "/app/pedidos")
    seen = []
    extension = ->(builder) { seen << builder.project_layout }

    Boto::App.new(namespace: BuilderTestProject, env_name: "test", error_output: StringIO.new,
                  extensions: [extension], project_layout: layout)

    assert_equal [layout], seen
  end

  private

  def build_app(extensions:, namespace: BuilderTestProject)
    Boto::App.new(namespace: namespace, env_name: "test", error_output: StringIO.new, extensions: extensions,
                  extension_options: { web: {} })
  end

  def json(app, verb, path) = JSON.parse(Rack::MockRequest.new(app).request(verb, path).body)
end
