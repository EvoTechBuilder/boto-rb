# frozen_string_literal: true

require "cgi/escape"
require "json"

module Boto
  module Scalar
    # No inline scripts or styles on purpose: the page works under a strict CSP.
    class Page
      INITIALIZER_NAME = "initializer.js"
      # Scalar's telemetry, request proxy, AI agent, MCP and developer toolbar (Share, Deploy, Generate SDK on
      # localhost) stay off: the UI only calls the API it documents.
      CONFIG = {
        telemetry: false,
        proxyUrl: "",
        agent: { disabled: true },
        mcp: { disabled: true },
        showDeveloperTools: "never",
        showToolbar: "never"
      }.freeze

      def initialize(title:, document_url:, assets_path:)
        @title = title
        @document_url = document_url
        @assets_path = assets_path
      end

      def html
        <<~HTML.freeze
          <!DOCTYPE html>
          <html lang="en">
          <head>
          <meta charset="utf-8">
          <title>#{escape(@title)}</title>
          <link rel="icon" href="#{escape(asset("ruby.svg"))}">
          <link rel="stylesheet" href="#{escape(asset("boto.css"))}">
          </head>
          <body>
          <div id="app"></div>
          <script src="#{escape(asset("standalone.js"))}"></script>
          <script src="#{escape(asset(INITIALIZER_NAME))}"></script>
          </body>
          </html>
        HTML
      end

      def initializer_js
        <<~JS.freeze
          window.Scalar.createApiReference("#app", #{config_literal});
        JS
      end

      private

      def asset(name)
        "#{@assets_path}/#{name}"
      end

      def escape(value)
        CGI.escapeHTML(value)
      end

      def config_literal
        JSON.generate(CONFIG.merge(url: @document_url)).gsub("</") { '<\/' }
      end
    end
  end
end
