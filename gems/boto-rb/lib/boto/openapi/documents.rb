# frozen_string_literal: true

module Boto
  module OpenAPI
    # The documents an app serves: one per API version, newest first, then the complete one.
    # Built once at boot; a request only looks its path up.
    class Documents
      Served = Data.define(:name, :path, :deprecated, :prefixed)
      LISTED_FIELDS = %i[name path deprecated].freeze

      # name is the version ("v2") in a listing, nil for the complete document.
      def initialize(app, path:, title:, version:, description: nil)
        @app = app
        @path = path
        @title = title
        @version = version
        @description = description
        @served = build
        @by_path = @served.to_h { |entry| [entry.path, entry] }.freeze
        @listing = @served.map { |entry| entry.to_h.slice(*LISTED_FIELDS).freeze }.freeze
      end

      # What the UIs need from each document: name, path and deprecated, newest version first.
      def listing = @listing

      def paths = @by_path.keys

      def find(path) = @by_path[path]

      private

      def build
        versions = @app.api_versions.reverse.map { |api_version| version_entry(api_version) }
        (versions << complete_entry).freeze
      end

      def complete_entry
        document = OpenAPI.generate(@app, title: @title, version: @version, description: @description)
        Served.new(name: nil, path: @path, deprecated: false, prefixed: PrefixedDocument.new(document))
      end

      def version_entry(api_version)
        name = api_version.name
        document = OpenAPI.generate(
          @app, title: @title, version: @version, description: @description, api_version: name
        )
        Served.new(
          name: name.to_s, path: OpenAPI.version_path(@path, name), deprecated: api_version.deprecated,
          prefixed: PrefixedDocument.new(document, base: "/#{name}")
        )
      end
    end
  end
end
