# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a :signature strategy of :auth without tolerance: accepts a captured signed request
      # forever. Reads only the plugin configuration: the authenticate :signature of each endpoint needs the app booted.
      # Only warns.
      class SignatureTolerance
        AUTH = :auth
        STRATEGIES = :strategies
        STRATEGY = :strategy
        TOLERANCE = :tolerance
        SIGNATURE = :signature
        SIGNATURE_CLASS = "Boto::Authentication::Signature"
        MESSAGE = "%<project>s: the :auth strategy %<name>s has no tolerance:, so a captured signed request is " \
                  "accepted forever (set tolerance: 300 in config/plugins.rb)"

        # configuration: the project's production Boto::Configuration; nil when it could not be evaluated.
        def initialize(project:, configuration:)
          @project = project
          @configuration = configuration
        end

        def warnings
          return [] unless @configuration&.declared?(AUTH)

          strategies.select { |_name, options| signature?(options) && options[TOLERANCE].nil? }
                    .map { |name, _options| format(MESSAGE, project: @project, name: name.inspect) }
        end

        private

        # The principal strategy (named after its own :strategy) and the named ones, as [name, options] pairs.
        def strategies
          auth = @configuration.options_of(AUTH) || {}
          named = auth[STRATEGIES].is_a?(Hash) ? auth[STRATEGIES].to_a : []
          [[auth[STRATEGY], auth], *named]
        end

        def signature?(options)
          strategy = options[STRATEGY]
          strategy == SIGNATURE || (strategy.is_a?(Class) && strategy.name == SIGNATURE_CLASS)
        end
      end
    end
  end
end
