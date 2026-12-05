# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # The Gemfile lines a new project starts with. The Boto gems have no version or require here:
      # Gemfile.projects sets the version, and Boto loads its own plugins without Bundler.require.
      class ProjectGems
        SECURITY_LINE = %(gem "boto-rb-security")
        DATA_LINE = %(gem "#{DatabaseGems::DATA_GEM}")
        TELEMETRY_LINE = %(gem "boto-rb-telemetry")
        WEB_LINE = %(gem "boto-rb-web")
        TAILWIND_LINE = %(gem "tailwindcss-ruby", "~> 4.0")
        TAILWIND = "tailwind"

        # template_gem: the gem that ships the template (boto-rb-gateway), nil for the official ones.
        # frontend: the spa's config/plugins.rb turns on :telemetry, which lives in its gem.
        # web: the project serves stateful views (boto-rb-web). css: "tailwind" adds the Tailwind binary gem.
        def initialize(http:, driver:, template_gem: nil, frontend: false, web: false, css: nil)
          @http = http
          @driver = driver
          @template_gem = template_gem
          @frontend = frontend
          @web = web
          @css = css
        end

        # http: the project owns a database (Boto::Templates.database?), so it gets the security plugins and the driver.
        # A library gets no gems, and a gateway gets none of these. A template that comes from a gem needs that gem
        # too: its plugins (like :gateway) live there.
        def lines
          [*template_line, *web_lines, *http_lines, *frontend_lines, *css_lines]
        end

        private

        def template_line = @template_gem ? [%(gem "#{@template_gem}")] : []

        def web_lines = @web ? [WEB_LINE] : []

        def http_lines
          return [] unless @http

          [SECURITY_LINE, DATA_LINE, DatabaseGems.driver_declaration(@driver)]
        end

        def frontend_lines = @frontend ? [TELEMETRY_LINE] : []

        def css_lines = @css == TAILWIND ? [TAILWIND_LINE] : []
      end
    end
  end
end
