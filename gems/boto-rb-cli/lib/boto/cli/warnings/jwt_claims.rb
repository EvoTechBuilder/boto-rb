# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a :jwt strategy of :auth without issuer: or audience: does not check that claim, so a
      # token meant for another service is accepted. Only warns.
      class JwtClaims
        AUTH = :auth
        STRATEGIES = :strategies
        STRATEGY = :strategy
        JWT = :jwt
        JWT_CLASS = "Boto::Authentication::Jwt"
        REQUIRED_CLAIMS = %i[issuer audience].freeze
        MESSAGE = "%<project>s: the :auth strategy %<name>s has no %<claim>s:, so the token's %<claim>s claim is not " \
                  "checked (set %<claim>s: in config/plugins.rb)"

        # configuration: the project's production Boto::Configuration; nil when it could not be evaluated.
        def initialize(project:, configuration:)
          @project = project
          @configuration = configuration
        end

        def warnings
          return [] unless @configuration&.declared?(AUTH)

          strategies.select { |_name, options| jwt?(options) }.flat_map do |name, options|
            missing_claims(options).map { format(MESSAGE, project: @project, name: name.inspect, claim: it) }
          end
        end

        private

        def missing_claims(options) = REQUIRED_CLAIMS.select { options[it].nil? }

        # The principal strategy (named after its own :strategy) and the named ones, as [name, options] pairs.
        def strategies
          auth = @configuration.options_of(AUTH) || {}
          named = auth[STRATEGIES].is_a?(Hash) ? auth[STRATEGIES].to_a : []
          [[auth[STRATEGY], auth], *named]
        end

        def jwt?(options)
          strategy = options[STRATEGY]
          strategy == JWT || (strategy.is_a?(Class) && strategy.name == JWT_CLASS)
        end
      end
    end
  end
end
