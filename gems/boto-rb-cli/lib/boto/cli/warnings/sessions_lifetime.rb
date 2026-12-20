# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a :sessions without expire_after: or max_age: keeps a session alive for as long as the
      # cookie lasts, in production. Only warns.
      class SessionsLifetime
        SESSIONS = :sessions
        LIFETIME_OPTIONS = %i[expire_after max_age].freeze
        MESSAGE = "%<project>s: :sessions has neither expire_after: nor max_age:, so a production session never " \
                  "expires (set expire_after: 8 * 3600, max_age: 24 * 3600 in config/plugins.rb)"

        # configuration: the project's production Boto::Configuration; nil when it could not be evaluated.
        def initialize(project:, configuration:)
          @project = project
          @configuration = configuration
        end

        def warnings
          return [] unless @configuration&.declared?(SESSIONS)
          return [] if @configuration.options_of(SESSIONS).keys.intersect?(LIFETIME_OPTIONS)

          [format(MESSAGE, project: @project)]
        end
      end
    end
  end
end
