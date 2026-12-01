# frozen_string_literal: true

module Boto
  module Plugins
    # Authenticates each request with one strategy (basic, bearer, api_key, ...) and stores the principal in env.
    class Auth < Boto::Plugin
      scope :endpoint

      STRATEGY_FORMAT = /\A[a-z][a-z0-9_]*\z/
      PRINCIPAL_KEY = "boto.principal"
      DEPRECATED_ALIASES = %i[Bearer Basic ApiKey].freeze
      # shortcut: Jwt and Signature move to Boto::Authentication in task 2, when this list goes away
      LEGACY_STRATEGIES = %w[jwt signature].freeze

      class << self
        # Old names kept for projects that still write Boto::Plugins::Auth::Bearer; removed in 1.0.
        def const_missing(name)
          return super unless DEPRECATED_ALIASES.include?(name)

          warn_deprecated_alias(name)
          Boto::Authentication.const_get(name, false)
        end

        private

        def warn_deprecated_alias(name)
          return unless deprecated_aliases_warned.add?(name)

          warn "Boto::Plugins::Auth::#{name} is deprecated; use Boto::Authentication::#{name} (removed in 1.0)"
        end

        def deprecated_aliases_warned
          @deprecated_aliases_warned ||= Set.new
        end

        def reset_deprecated_aliases_warned
          @deprecated_aliases_warned = Set.new
        end
      end

      attr_reader :strategy

      # The strategy adds its own statuses (e.g. a signature that reads the body answers 413).
      def error_statuses
        [Boto::Error::Unauthorized::STATUS, *strategy_error_statuses]
      end

      def call(env, app)
        principal = strategy.call(env)
        return Boto::Error::Unauthorized.new(strategy.challenge).to_response unless principal

        env[PRINCIPAL_KEY] = principal
        app.call(env)
      end

      private

      def strategy_error_statuses
        strategy.respond_to?(:error_statuses) ? strategy.error_statuses : []
      end

      def configure(strategy:, **options)
        @strategy = build_strategy(strategy, options)
      end

      def build_strategy(name, options)
        strategy_class(name).new(**options)
      end

      def strategy_class(name)
        klass = name.is_a?(Class) ? authentication_subclass(name) : named_strategy(name)
        klass || raise(ArgumentError, "unknown auth strategy #{name.inspect}")
      end

      def named_strategy(name)
        return unless STRATEGY_FORMAT.match?(name.to_s)

        const_name = name.to_s.split("_").map(&:capitalize).join
        return authentication_subclass(Boto::Authentication.const_get(const_name, false)) if defined_scheme?(const_name)

        legacy_strategy(name, const_name)
      end

      def defined_scheme?(const_name)
        Boto::Authentication.const_defined?(const_name, false)
      end

      def authentication_subclass(klass)
        klass if klass.is_a?(Class) && klass < Boto::Authentication
      end

      # shortcut: removed with LEGACY_STRATEGIES in task 2
      def legacy_strategy(name, const_name)
        self.class.const_get(const_name, false) if LEGACY_STRATEGIES.include?(name.to_s)
      end
    end
  end
end
