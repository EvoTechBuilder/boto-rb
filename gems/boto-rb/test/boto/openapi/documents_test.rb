# frozen_string_literal: true

require "test_helper"
require "stringio"
require "json"

module DocumentsTestShop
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

module DocumentsTestPlain
  class Health < Boto::Endpoint
    get "/health"
    def call = { ok: true }
  end
end

module Boto
  module OpenAPI
    class DocumentsTest < Minitest::Test
      def app(namespace: DocumentsTestShop, api_versions: { v1: { deprecated: true, sunset: "2027-06-30" } })
        Boto::App.new(namespace: namespace, env_name: "test", error_output: StringIO.new, api_versions: api_versions)
      end

      def documents(application = app)
        Documents.new(application, path: "/openapi.json", title: "shop", version: "1.0.0")
      end

      def test_listing_is_the_newest_version_first_and_the_complete_document_last
        assert_equal [
          { name: "v2", path: "/openapi/v2.json", deprecated: false },
          { name: "v1", path: "/openapi/v1.json", deprecated: true },
          { name: nil, path: "/openapi.json", deprecated: false }
        ], documents.listing
      end

      def test_listing_is_frozen
        assert_predicate documents.listing, :frozen?
      end

      def test_without_versions_only_the_complete_document_is_listed
        listing = documents(app(namespace: DocumentsTestPlain, api_versions: {})).listing

        assert_equal [{ name: nil, path: "/openapi.json", deprecated: false }], listing
      end

      def test_find_returns_the_entry_of_a_served_path
        assert_equal "v1", documents.find("/openapi/v1.json").name
        assert_nil documents.find("/openapi/v9.json")
      end

      def test_each_entry_carries_the_document_of_its_version
        json = JSON.parse(documents.find("/openapi/v2.json").prefixed.json_for("/catalogo"))

        assert_equal [{ "url" => "/catalogo/v2" }], json["servers"]
        assert_equal "v2", json["info"]["version"]
        assert_equal %w[/health /products/{id}], json["paths"].keys.sort
      end

      def test_complete_entry_keeps_the_version_of_the_project_and_all_paths
        json = JSON.parse(documents.find("/openapi.json").prefixed.json_for(nil))

        assert_equal "1.0.0", json["info"]["version"]
        assert_equal %w[/health /v1/products/{id} /v2/products/{id}], json["paths"].keys.sort
      end
    end
  end
end
