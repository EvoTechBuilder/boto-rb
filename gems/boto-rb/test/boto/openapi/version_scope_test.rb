# frozen_string_literal: true

require "test_helper"
require "stringio"

module VersionScopeTestShop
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
    class Root < Boto::Endpoint
      get "/"
      def call = { version: 2 }
    end

    class Lookup < Boto::Endpoint
      get "/products/:id"
      param :id, Integer
      def call(id:) = { id: }
    end
  end
end

module Boto
  module OpenAPI
    class VersionScopeTest < Minitest::Test
      NAMESPACE = VersionScopeTestShop

      def app
        Boto::App.new(namespace: NAMESPACE, env_name: "test", error_output: StringIO.new)
      end

      def test_complete_scope_has_every_endpoint_and_the_declared_routes
        scope = VersionScope.new(app, nil)

        assert_equal 4, scope.endpoints.size
        assert_equal ["GET", "/v2/products/:id"], scope.route_for(NAMESPACE::V2::Lookup)
        assert_nil scope.label
        assert_nil scope.prefix
      end

      def test_version_scope_has_its_endpoints_and_the_unversioned_ones
        scope = VersionScope.new(app, :v2)

        assert_equal [NAMESPACE::Health, NAMESPACE::V2::Lookup, NAMESPACE::V2::Root].sort_by(&:name),
                     scope.endpoints.sort_by(&:name)
        assert_equal "v2", scope.label
        assert_equal "/v2", scope.prefix
      end

      def test_version_scope_drops_the_prefix_from_its_paths
        scope = VersionScope.new(app, :v2)

        assert_equal ["GET", "/products/:id"], scope.route_for(NAMESPACE::V2::Lookup)
        assert_equal ["GET", "/"], scope.route_for(NAMESPACE::V2::Root)
        assert_equal ["GET", "/health"], scope.route_for(NAMESPACE::Health)
      end

      def test_unknown_version_is_an_error
        error = assert_raises(ArgumentError) { VersionScope.new(app, :v9) }

        assert_equal "openapi: unknown api_version :v9", error.message
      end
    end
  end
end
