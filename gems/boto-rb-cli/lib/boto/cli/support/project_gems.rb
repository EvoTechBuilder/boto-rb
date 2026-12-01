# frozen_string_literal: true

module Boto
  module CLI
    # The Gemfile lines a new project starts with. The Boto gems have no version or require here:
    # Gemfile.projects sets the version, and Boto loads its own plugins without Bundler.require.
    class ProjectGems
      SECURITY_LINE = %(gem "boto-rb-security")
      DATA_LINE = %(gem "#{DatabaseGems::DATA_GEM}")

      # template_gem: the gem that ships the template (boto-rb-gateway), nil for the official ones.
      def initialize(http:, driver:, template_gem: nil)
        @http = http
        @driver = driver
        @template_gem = template_gem
      end

      # Only HTTP templates use the security plugins and the database, so a library gets no gems. A template that
      # comes from a gem needs that gem too: its plugins (like :gateway) live there.
      def lines
        [*template_line, *http_lines]
      end

      private

      def template_line = @template_gem ? [%(gem "#{@template_gem}")] : []

      def http_lines
        return [] unless @http

        [SECURITY_LINE, DATA_LINE, DatabaseGems.driver_declaration(@driver)]
      end
    end
  end
end
