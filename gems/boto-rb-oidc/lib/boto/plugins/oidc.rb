# frozen_string_literal: true

module Boto
  module Plugins
    # OpenID Connect and OAuth 2.0 logins: plugin.use :oidc, providers: { corp: { ... } }. The endpoints reach it
    # through `oidc` (Boto::Oidc::EndpointHelpers). A provider that is down at boot does not stop the boot: the next
    # login or health check retries it, at most once per retry interval.
    class Oidc < Boto::Plugin
      DEFAULT_SESSION_KEY = "boto.oidc"
      DEFAULT_RETURN_TO = "/"
      FLOW_KEY = "flow"
      RETRY_INTERVAL = 30
      HEALTH_CHECK = :oidc
      SESSIONS_PLUGIN = :sessions
      PROVIDERS_MESSAGE = "oidc: providers must be a Hash of name => options"
      SESSION_KEY_MESSAGE = "oidc: session_key must be a non-empty String"
      RETURN_TO_MESSAGE = "oidc: return_to_default must be a path of this site"
      ROTATE_MESSAGE = "oidc: rotate_session is false: sign_in keeps the session it had (session fixation)"
      MISSING_SESSIONS = "oidc needs plugin.use :sessions, declared before :oidc in config/plugins.rb"
      WEAKENED_MESSAGE = "oidc %<provider>s: %<option>s: %<reason>s"
      NOT_LOADED_MESSAGE = "oidc %<provider>s: not loaded yet (%<error>s); retried on the next login or health check"

      # Checked at attach: the endpoints read the login from the session the :sessions plugin keeps.
      def attach(app)
        return if app.plugins.any? { |plugin| plugin.class.plugin_name == SESSIONS_PLUGIN }

        raise ArgumentError, MISSING_SESSIONS
      end

      def start
        @slots.each_value(&:start)
        warn_boot
      end

      attr_reader :session_key, :return_to_default, :session_login, :log

      def slot(name) = @slots[name.to_sym]

      # Every provider of the plugin, so the boto check reads their weakened options without starting them.
      def slots = @slots.values

      def health_checks = { HEALTH_CHECK => -> { @slots.each_value.all?(&:ready?) } }

      def inspect = "#<#{self.class} providers=#{@slots.keys.inspect}>"

      private

      def configure(providers: {}, session_key: DEFAULT_SESSION_KEY, return_to_default: DEFAULT_RETURN_TO,
                    rotate_session: true, client_factory: Boto::OAuth2::HttpClient::DEFAULT_CLIENT_FACTORY,
                    clock: Time, retry_interval: RETRY_INTERVAL, log: $stderr)
        @session_key = checked_session_key(session_key)
        @return_to_default = checked_return_to(return_to_default)
        @rotate_session = checked_boolean(rotate_session)
        @log = log
        @session_login = Boto::OAuth2::SessionLogin.new(session_key: @session_key, rotate_session: @rotate_session)
        @slots = build_slots(providers, client_factory:, clock:, retry_interval:).freeze
      end

      def build_slots(providers, client_factory:, clock:, retry_interval:)
        raise ArgumentError, PROVIDERS_MESSAGE unless providers.is_a?(Hash)

        providers.to_h do |name, options|
          provider = name.to_sym
          config = build_config(provider, options)
          [provider, Boto::Oidc::ProviderSlot.new(name: provider, config:, client_factory:, clock:, retry_interval:)]
        end
      end

      def build_config(provider, options)
        Boto::Oidc::ProviderConfig.build(provider:, options:, env_name:, session_key: flow_key(provider),
                                         return_to_default: @return_to_default)
      end

      # The pending login of each provider waits under its own key, so a login in progress leaves the one signed in.
      def flow_key(provider) = "#{@session_key}.#{FLOW_KEY}.#{provider}"

      def checked_session_key(value)
        raise ArgumentError, SESSION_KEY_MESSAGE unless value.is_a?(String) && !value.empty?

        value
      end

      def checked_return_to(value)
        safe = value.is_a?(String) && Boto::OAuth2::Authorization::SAFE_PATH.match?(value)
        raise ArgumentError, RETURN_TO_MESSAGE unless safe

        value
      end

      def checked_boolean(value)
        raise ArgumentError, "oidc: rotate_session must be true or false" unless [true, false].include?(value)

        value
      end

      def warn_boot
        @slots.each_value { |slot| warn_slot(slot) }
        @log.puts(ROTATE_MESSAGE) unless @rotate_session
      end

      def warn_slot(slot)
        slot.weakened_options.each do |entry|
          @log.puts(format(WEAKENED_MESSAGE, provider: slot.name, option: entry.option, reason: entry.reason))
        end
        return if slot.ready?

        @log.puts(format(NOT_LOADED_MESSAGE, provider: slot.name, error: slot.error))
      end
    end
  end
end
