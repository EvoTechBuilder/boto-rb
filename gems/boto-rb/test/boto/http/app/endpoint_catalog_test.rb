# frozen_string_literal: true

require "test_helper"

module EndpointCatalogFakes
  class Index < Boto::Endpoint
    get "/items"

    def call = []
  end

  class Show < Boto::Endpoint
    get "/items/:id"
    param :id, Integer

    def call(id:) = { id: id }
  end
end

module EndpointCatalogBroken
  class Undeclared < Boto::Endpoint
    get "/items/:id"

    def call(id:) = { id: id }
  end
end

module EndpointCatalogSkips
  class Skipper < Boto::Endpoint
    get "/skipped"
    skip :auth

    def call = []
  end
end

class Boto::AppEndpointCatalogTest < Minitest::Test
  def test_discovers_the_endpoints_sorted_by_name
    catalog = build(EndpointCatalogFakes)

    assert_equal [EndpointCatalogFakes::Index, EndpointCatalogFakes::Show], catalog.endpoints
  end

  def test_records_the_route_of_each_endpoint
    catalog = build(EndpointCatalogFakes)

    assert_equal ["GET", "/items"], catalog.routes[EndpointCatalogFakes::Index]
    assert_equal ["GET", "/items/:id"], catalog.routes[EndpointCatalogFakes::Show]
  end

  def test_path_param_without_a_declared_param_fails_at_boot
    error = assert_raises(Boto::App::BootError) { build(EndpointCatalogBroken) }

    assert_equal "EndpointCatalogBroken::Undeclared: path param :id is not declared", error.message
  end

  def test_skipping_a_plugin_that_is_not_enabled_fails_at_boot
    error = assert_raises(Boto::App::BootError) { build(EndpointCatalogSkips) }

    assert_equal "EndpointCatalogSkips::Skipper: skip :auth but plugin :auth is not enabled", error.message
  end

  private

  def build(namespace)
    router = Boto::Router.new
    entry_builder = Boto::App::EntryBuilder.new(
      endpoint_plugins: [], env_name: "production", env: nil, file_types: Boto::FormFile::TypeRegistry::DEFAULT,
      plugin_wrapper: nil, on_error: ->(error) { raise error }, runner: ->(*) { [200, {}, []] }
    )
    Boto::App::EndpointCatalog.new(
      namespace: namespace, api_versions: {}, global_plugins: [], endpoint_plugins: [],
      env_name: "production", env: nil, router: router, entry_builder: entry_builder
    )
  end
end
