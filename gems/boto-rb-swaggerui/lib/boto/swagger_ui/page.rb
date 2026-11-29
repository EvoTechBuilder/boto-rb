# frozen_string_literal: true

require "cgi/escape"
require "json"

module Boto
  module SwaggerUi
    # No inline scripts on purpose: the page works under a strict CSP.
    class Page
      INITIALIZER_NAME = "initializer.js"
      COMPLETE_NAME = "all versions"

      # One entry of the Swagger UI picker, one per API version, newest first.
      Version = Data.define(:name, :url)

      def initialize(title:, document_url:, assets_path:, versions: [])
        @title = title
        @document_url = document_url
        @assets_path = assets_path
        @versions = versions.freeze
      end

      def html
        <<~HTML.freeze
          <!DOCTYPE html>
          <html lang="en">
          <head>
          <meta charset="utf-8">
          <title>#{escape(@title)}</title>
          <link rel="stylesheet" href="#{escape(asset("swagger-ui.css"))}">
          <link rel="stylesheet" href="#{escape(asset("boto.css"))}">
          </head>
          <body>
          <div id="swagger-ui"></div>
          <script src="#{escape(asset("swagger-ui-bundle.js"))}"></script>
          <script src="#{escape(asset("swagger-ui-standalone-preset.js"))}"></script>
          <script src="#{escape(asset(INITIALIZER_NAME))}"></script>
          </body>
          </html>
        HTML
      end

      def initializer_js
        <<~JS.freeze
          window.onload = function () { window.ui = SwaggerUIBundle({ #{document_options}, dom_id: "#swagger-ui", deepLinking: true, presets: [SwaggerUIBundle.presets.apis, SwaggerUIStandalonePreset], layout: "StandaloneLayout" }); };
        JS
      end

      private

      def asset(name)
        "#{@assets_path}/#{name}"
      end

      def escape(value)
        CGI.escapeHTML(value)
      end

      # With versions, the picker lists them and opens the newest; "urls.primaryName" sets that default.
      def document_options
        return "url: #{script_literal(@document_url)}" if @versions.empty?

        "urls: #{script_literal(picker_urls)}, \"urls.primaryName\": #{script_literal(@versions.first.name)}"
      end

      def picker_urls
        @versions.map { |version| { url: version.url, name: version.name } } +
          [{ url: @document_url, name: COMPLETE_NAME }]
      end

      # Escaping "</" stops a value from closing the <script> element it sits in.
      def script_literal(value)
        JSON.generate(value).gsub("</") { '<\/' }
      end
    end
  end
end
