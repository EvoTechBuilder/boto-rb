# frozen_string_literal: true

module Boto
  module CLI
    # The Gemfile lines a new project starts with. The Boto gems have no version or require here:
    # Gemfile.projects sets the version, and Boto loads its own plugins without Bundler.require.
    class ProjectGems
      SECURITY_LINE = %(gem "boto-rb-security")
      DATA_LINE = %(gem "#{DatabaseGems::DATA_GEM}")

      def initialize(http:, driver:)
        @http = http
        @driver = driver
      end

      # Only HTTP templates use the security plugins and the database, so a library gets no gems.
      def lines
        return [] unless @http

        [SECURITY_LINE, DATA_LINE, DatabaseGems.driver_declaration(@driver)]
      end
    end
  end
end
