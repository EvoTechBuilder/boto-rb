# frozen_string_literal: true

require "test_helper"
require "stringio"

module AppVersionDocs
  class Health < Boto::Endpoint
    get "/health"
    def call = { ok: true }
  end

  module V1
    class Lookup < Boto::Endpoint
      get "/products/:id"
      param :id, Integer
      def call(id:) = { id: }
    end
  end

  module V2
    class Lookup < Boto::Endpoint
      get "/products/:id"
      param :id, Integer
      def call(id:) = { id: }
    end
  end
end

module AppVersionSchemas
  class OldItem < Boto::Schema
    field :id, Integer
  end

  class NewItem < Boto::Schema
    field :id, Integer
    field :name, String
  end

  module V1
    class Show < Boto::Endpoint
      get "/items/:id"
      param :id, Integer
      returns OldItem
      def call(id:) = { id: }
    end
  end

  module V2
    class Show < Boto::Endpoint
      get "/items/:id"
      param :id, Integer
      returns NewItem
      def call(id:) = { id: }
    end
  end
end

module AppVersionCollision
  class Index < Boto::Endpoint
    get "/products"
    def call = []
  end

  module V2
    class Index < Boto::Endpoint
      get "/products"
      def call = []
    end
  end
end

class OpenAPIApiVersionTest < Minitest::Test
  DECLARED_V1 = { v1: { deprecated: true, sunset: "2027-06-30" } }.freeze

  def document(namespace = AppVersionDocs, api_versions: DECLARED_V1)
    generate(namespace: namespace, api_versions: api_versions)
  end

  def version_document(name, namespace = AppVersionDocs)
    generate(namespace: namespace, api_version: name)
  end

  def generate(namespace: AppVersionDocs, api_versions: DECLARED_V1, api_version: nil)
    app = Boto::App.new(namespace: namespace, env_name: "test", error_output: StringIO.new,
                        api_versions: api_versions)
    Boto::OpenAPI.generate(app, title: "docs", version: "development", api_version: api_version)
  end

  def test_paths_carry_the_version_prefix
    assert_equal %w[/health /v1/products/{id} /v2/products/{id}], document["paths"].keys.sort
  end

  def test_unversioned_endpoint_keeps_its_path
    assert_equal ["get"], document["paths"]["/health"].keys
  end

  def test_complete_document_marks_only_the_operations_of_a_deprecated_version
    paths = document["paths"]

    assert_equal true, paths["/v1/products/{id}"]["get"]["deprecated"]
    refute paths["/v2/products/{id}"]["get"].key?("deprecated")
    refute paths["/health"]["get"].key?("deprecated")
  end

  def test_version_document_has_only_its_endpoints_and_the_unversioned_ones
    assert_equal %w[/health /products/{id}], version_document(:v2)["paths"].keys.sort
    assert_equal %w[/health /products/{id}], version_document(:v1)["paths"].keys.sort
  end

  def test_version_document_info_and_servers_name_the_version
    doc = version_document(:v2)

    assert_equal({ "title" => "docs", "version" => "v2" }, doc["info"])
    assert_equal [{ "url" => "/v2" }], doc["servers"]
  end

  def test_complete_document_has_no_servers
    refute document.key?("servers")
  end

  def test_version_document_marks_its_operations_when_the_version_is_deprecated
    v1 = version_document(:v1)

    assert_equal true, v1["paths"]["/products/{id}"]["get"]["deprecated"]
    refute v1["paths"]["/health"]["get"].key?("deprecated")
    refute version_document(:v2)["paths"]["/products/{id}"]["get"].key?("deprecated")
  end

  def test_version_document_keeps_only_the_schemas_its_endpoints_reach
    assert_equal %w[NewItem Problem], version_document(:v2, AppVersionSchemas)["components"]["schemas"].keys.sort
    assert_equal %w[OldItem Problem], version_document(:v1, AppVersionSchemas)["components"]["schemas"].keys.sort
  end

  def test_version_document_path_that_an_unversioned_endpoint_also_uses_is_an_error
    error = assert_raises(ArgumentError) do
      generate(namespace: AppVersionCollision, api_versions: {}, api_version: :v2)
    end

    assert_equal "openapi: /products is both unversioned and in v2", error.message
  end

  def test_complete_document_keeps_both_paths_of_the_collision
    paths = document(AppVersionCollision, api_versions: {})["paths"]

    assert_equal %w[/products /v2/products], paths.keys.sort
  end

  def test_unknown_version_is_an_error
    error = assert_raises(ArgumentError) { version_document(:v9) }

    assert_equal "openapi: unknown api_version :v9", error.message
  end

  def test_a_path_collision_in_development_is_a_boot_error
    error = assert_raises(Boto::App::BootError) do
      Boto::App.new(namespace: AppVersionCollision, env_name: "development", error_output: StringIO.new)
    end

    assert_equal "openapi: /products is both unversioned and in v2", error.message
  end
end
