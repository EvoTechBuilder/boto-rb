# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "json"

module AppVersionShop
  class Health < Boto::Endpoint
    get "/health"
    def call = { ok: true }
  end

  module V1
    module Products
      class Index < Boto::Endpoint
        get "/products"
        def call = [{ id: 1 }]
      end

      class Show < Boto::Endpoint
        get "/products/:id"
        param :id, Integer
        def call(id:) = id == 404 ? not_found : { id:, version: 1 }
      end
    end
  end

  module V2
    class Root < Boto::Endpoint
      get "/"
      def call = { version: 2 }
    end

    module Products
      class Show < Boto::Endpoint
        get "/products/:id"
        param :id, Integer
        def call(id:) = { id:, version: 2 }
      end
    end
  end
end

module AppVersionLegacy
  module V1
    class Ping < Boto::Endpoint
      get "/ping"
      def call = { pong: true }
    end
  end
end

module AppVersionRepeat
  module V2
    class Index < Boto::Endpoint
      get "/v2/products"
      def call = []
    end
  end
end

module AppVersionOrphan
  module V1
    class Ping < Boto::Endpoint
      get "/ping"
      def call = {}
    end
  end
end

module AppVersionPlain
  class Health < Boto::Endpoint
    get "/health"
    def call = { ok: true }
  end
end

# A version segment later in the route (or a V2 module inside the v1 folder) is part of the v1 route.
module AppVersionNested
  module V1
    class ListV2 < Boto::Endpoint
      get "/products/v2/list"
      def call = { route: "v1 folder" }
    end

    module Products
      module V2
        class List < Boto::Endpoint
          get "/products/v2/inner"
          def call = { route: "v1/products/v2 folder" }
        end
      end
    end
  end
end

class AppApiVersionTest < Minitest::Test
  SUNSET_HTTP = "Wed, 30 Jun 2027 00:00:00 GMT"
  V1_DECLARATION = { v1: { deprecated: true, sunset: "2027-06-30" } }.freeze

  def build_app(namespace = AppVersionShop, api_versions: {})
    Boto::App.new(namespace: namespace, env_name: "test", error_output: StringIO.new, api_versions: api_versions)
  end

  def request(app) = Rack::MockRequest.new(app)

  def test_versioned_routes_answer_with_their_prefix
    app = build_app
    http = request(app)

    assert_equal 200, http.get("/v1/products/7").status
    assert_equal({ "id" => 7, "version" => 2 }, JSON.parse(http.get("/v2/products/7").body))
    assert_equal({ "version" => 2 }, JSON.parse(http.get("/v2").body))
  end

  def test_a_later_version_segment_belongs_to_the_route
    app = build_app(AppVersionNested)
    http = request(app)

    assert_equal 200, http.get("/v1/products/v2/list").status
    assert_equal 200, http.get("/v1/products/v2/inner").status
    assert_equal [:v1], app.api_versions.map(&:name)
  end

  def test_unversioned_endpoints_keep_their_route
    http = request(build_app)

    assert_equal({ "ok" => true }, JSON.parse(http.get("/health").body))
    assert_equal 404, http.get("/products/7").status
  end

  def test_head_answers_a_versioned_get
    response = request(build_app).head("/v2/products/7")

    assert_equal 200, response.status
    assert_equal "", response.body
  end

  def test_method_not_allowed_lists_the_verbs_of_the_prefixed_route
    response = request(build_app).post("/v2/products/7")

    assert_equal 405, response.status
    assert_equal "GET, HEAD", response.headers["allow"]
  end

  def test_route_for_returns_the_prefixed_route
    app = build_app

    assert_equal ["GET", "/v2/products/:id"], app.route_for(AppVersionShop::V2::Products::Show)
    assert_equal ["GET", "/v2"], app.route_for(AppVersionShop::V2::Root)
    assert_equal AppVersionShop::Health.route, app.route_for(AppVersionShop::Health)
  end

  def test_declared_route_that_repeats_the_version_is_a_boot_error
    error = assert_raises(Boto::App::BootError) { build_app(AppVersionRepeat) }

    assert_equal "AppVersionRepeat::V2::Index: route /v2/products already starts with /v2; " \
                 "the folder adds it, declare /products", error.message
  end

  def test_declared_version_without_endpoints_is_a_boot_error
    error = assert_raises(Boto::App::BootError) { build_app(api_versions: { v3: {} }) }

    assert_equal "api_version :v3 has no endpoints (found: v1, v2)", error.message
  end

  def test_declared_version_without_any_endpoint_says_none_found
    error = assert_raises(Boto::App::BootError) { build_app(AppVersionOrphan, api_versions: { v2: {} }) }

    assert_equal "api_version :v2 has no endpoints (found: v1)", error.message
  end

  def test_api_versions_lists_the_found_versions_with_their_declaration
    app = build_app(api_versions: V1_DECLARATION)

    assert_equal [[:v1, true, Date.new(2027, 6, 30)], [:v2, false, nil]],
                 app.api_versions.map { [_1.name, _1.deprecated, _1.sunset] }
  end

  def test_deprecated_version_answers_with_deprecation_and_sunset
    response = request(build_app(api_versions: V1_DECLARATION)).get("/v1/products/7")

    assert_equal 200, response.status
    assert_equal "true", response.headers["deprecation"]
    assert_equal SUNSET_HTTP, response.headers["sunset"]
  end

  def test_current_version_has_no_deprecation_headers
    response = request(build_app(api_versions: V1_DECLARATION)).get("/v2/products/7")

    refute response.headers.key?("deprecation")
    refute response.headers.key?("sunset")
  end

  def test_unversioned_endpoint_has_no_deprecation_headers
    response = request(build_app(api_versions: V1_DECLARATION)).get("/health")

    refute response.headers.key?("deprecation")
  end

  def test_deprecation_headers_are_added_to_error_responses
    http = request(build_app(api_versions: V1_DECLARATION))

    invalid = http.get("/v1/products/abc")
    missing = http.get("/v1/products/404")

    assert_equal [422, "true"], [invalid.status, invalid.headers["deprecation"]]
    assert_equal [404, "true"], [missing.status, missing.headers["deprecation"]]
    assert_equal SUNSET_HTTP, missing.headers["sunset"]
  end

  def test_deprecation_without_sunset_sends_only_deprecation
    app = build_app(AppVersionLegacy, api_versions: { v1: { deprecated: true } })
    response = request(app).get("/v1/ping")

    assert_equal "true", response.headers["deprecation"]
    refute response.headers.key?("sunset")
  end

  def test_mounting_the_same_namespace_twice_keeps_one_prefix
    first = build_app
    second = build_app

    assert_equal ["GET", "/v2/products/:id"], first.route_for(AppVersionShop::V2::Products::Show)
    assert_equal ["GET", "/v2/products/:id"], second.route_for(AppVersionShop::V2::Products::Show)
    assert_equal 200, request(second).get("/v2/products/7").status
  end

  def development_app(namespace = AppVersionShop, api_versions: V1_DECLARATION)
    Boto::App.new(namespace: namespace, env_name: "development", error_output: StringIO.new,
                  api_versions: api_versions)
  end

  def test_development_serves_a_document_per_version_next_to_the_complete_one
    http = request(development_app)
    v1 = http.get("/openapi/v1.json")
    v2 = JSON.parse(http.get("/openapi/v2.json").body)

    assert_equal 200, v1.status
    assert_equal ["v1", nil], [JSON.parse(v1.body)["info"]["version"], JSON.parse(v1.body)["servers"]]
    refute v2.key?("servers")
    assert_equal 200, http.get("/openapi.json").status
  end

  def test_development_version_document_takes_the_script_name_as_servers
    response = request(development_app).get("/openapi/v2.json", "SCRIPT_NAME" => "/catalogo")

    assert_equal [{ "url" => "/catalogo" }], JSON.parse(response.body)["servers"]
  end

  def test_development_version_documents_are_listed_newest_first
    assert_equal [["v2", "/openapi/v2.json", false], ["v1", "/openapi/v1.json", true], [nil, "/openapi.json", false]],
                 development_app.documents.map { [_1[:name], _1[:path], _1[:deprecated]] }
  end

  def test_development_without_versions_serves_only_the_complete_document
    http = request(development_app(AppVersionPlain, api_versions: {}))

    assert_equal 404, http.get("/openapi/v1.json").status
    assert_equal 200, http.get("/openapi.json").status
    assert_equal [nil], development_app(AppVersionPlain, api_versions: {}).documents.map { _1[:name] }
  end

  def test_production_lists_no_documents
    app = build_app(AppVersionPlain, api_versions: {})

    assert_empty app.documents
  end
end
