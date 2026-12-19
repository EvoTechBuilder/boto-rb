# frozen_string_literal: true

module Boto
  module Plugins
    # Authenticates each request with one strategy (basic, bearer, api_key, ...) and stores the principal in env.
    class Auth < Boto::Plugin
      scope :endpoint

      STRATEGY_FORMAT = /\A[a-z][a-z0-9_]*\z/
      BUILT_IN = %i[basic bearer api_key jwt signature].freeze
      PRINCIPAL_KEY = "boto.principal"

      attr_reader :strategy, :scheme_name

      # Reads the strategy's lambda secrets at boot, so a missing one fails the start, not the first request.
      def start = [strategy, *@strategies.values].each(&:load!)

      # The strategy adds its own statuses (e.g. a signature that reads the body answers 413).
      def error_statuses
        [Boto::Error::Unauthorized::STATUS, *strategy_error_statuses]
      end

      def named_strategy?(name) = @strategies.key?(strategy_key(name))

      # A copy that uses the named strategy. It shares the instance, so each name is built once, at boot.
      def for_strategy(name)
        instance = named_instance(name)
        dup.tap { |copy| copy.use_strategy(name.to_s, instance) }
      end

      # The login endpoint signs with the same :jwt that verifies the requests after it.
      def issue_token(claims, expires_in:, strategy: nil)
        signer = strategy.nil? ? self.strategy : named_instance(strategy)
        unless signer.is_a?(Boto::Authentication::Jwt)
          raise ArgumentError, "issue_token needs a :jwt strategy, got #{signer.class}"
        end

        signer.issue(claims, expires_in: expires_in)
      end

      # Every scheme, the named ones too: they share the instances that for_strategy copies.
      def attach(app)
        [strategy, *@strategies.values].each { |scheme| scheme.attach(app) }
      end

      def call(env, app)
        principal = strategy.call(env)
        return strategy.unauthorized(env) unless principal

        env[PRINCIPAL_KEY] = principal
        app.call(env)
      end

      protected

      def use_strategy(name, instance)
        @scheme_name = name
        @strategy = instance
      end

      private

      def strategy_error_statuses
        strategy.respond_to?(:error_statuses) ? strategy.error_statuses : []
      end

      def configure(strategy:, strategies: {}, **options)
        @strategy = build_strategy(strategy, options)
        @strategies = build_named_strategies(strategies)
      end

      def build_named_strategies(definitions)
        raise ArgumentError, "auth strategies must be a Hash, got #{definitions.class}" unless definitions.is_a?(Hash)

        definitions.to_h { |name, definition| [named_key(name), build_named_strategy(name, definition)] }.freeze
      end

      def named_key(name)
        unless name.is_a?(Symbol) && STRATEGY_FORMAT.match?(name.to_s)
          raise ArgumentError, "auth strategy name #{name.inspect} must be a Symbol like :admin"
        end
        if BUILT_IN.include?(name)
          raise ArgumentError, "auth strategy name #{name.inspect} is a built-in scheme; pick another name"
        end

        name
      end

      def build_named_strategy(name, definition)
        unless definition.is_a?(Hash) && definition.key?(:strategy)
          raise ArgumentError, "auth strategy #{name.inspect} must be a Hash with a strategy: key"
        end

        build_strategy(definition[:strategy], definition.except(:strategy))
      end

      def named_instance(name)
        @strategies.fetch(strategy_key(name)) { raise ArgumentError, "unknown auth strategy #{name.inspect}" }
      end

      def strategy_key(name) = name.to_s.to_sym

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
        authentication_subclass(Boto::Authentication.const_get(const_name, false)) if defined_scheme?(const_name)
      end

      def defined_scheme?(const_name)
        Boto::Authentication.const_defined?(const_name, false)
      end

      def authentication_subclass(klass)
        klass if klass.is_a?(Class) && klass < Boto::Authentication
      end
    end
  end
end
