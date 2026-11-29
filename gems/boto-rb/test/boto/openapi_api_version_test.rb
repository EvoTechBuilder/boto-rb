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

class OpenAPIApiVersionTest < Minitest::Test
  def document
    app = Boto::App.new(namespace: AppVersionDocs, env_name: "test", error_output: StringIO.new,
                        api_versions: { v1: { deprecated: true, sunset: "2027-06-30" } })
    Boto::OpenAPI.generate(app, title: "docs", version: "development")
  end

  def test_paths_carry_the_version_prefix
    assert_equal %w[/health /v1/products/{id} /v2/products/{id}], document["paths"].keys.sort
  end

  def test_unversioned_endpoint_keeps_its_path
    assert_equal ["get"], document["paths"]["/health"].keys
  end
end
