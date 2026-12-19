# frozen_string_literal: true

module Boto
  module Oidc
    # One provider of the :oidc plugin: its Login, once load! has read the discovery and the keys. A failed load is
    # kept and retried, at most once per retry interval, by the next login or health check, so a provider that is down
    # at boot does not stop the boot. Only the error's class is kept: the message may carry the provider's answer.
    class ProviderSlot
      KEEP_TOKENS = :keep_tokens

      attr_reader :name, :config, :error

      def initialize(name:, config:, client_factory:, clock:, retry_interval:)
        @name = name
        @config = config
        @client_factory = client_factory
        @clock = clock
        @retry_interval = retry_interval
        @loaded = nil
        @login = nil
        @error = nil
        @next_attempt_at = nil
        @loading = false
      end

      def start = attempt

      def ready?
        attempt if due?
        !@loaded.nil?
      end

      def login
        ready? ? @login : nil
      end

      def loaded
        ready? ? @loaded : nil
      end

      def weakened_options = @config.weakened_options

      def keeps_tokens? = @config.login_options[KEEP_TOKENS] == true

      private

      def due?
        return false if @loaded || @loading

        @next_attempt_at.nil? || @clock.now >= @next_attempt_at
      end

      def attempt
        @loading = true
        loaded = @config.load!(client_factory: @client_factory)
        @login = build_login(loaded)
        @loaded = loaded
        @error = nil
      rescue StandardError => e
        @error = e.class.name
        @next_attempt_at = @clock.now + @retry_interval
      ensure
        @loading = false
      end

      def build_login(loaded)
        Login.new(provider: @name, loaded:, options: @config.login_options,
                  http: @config.userinfo_http(loaded, client_factory: @client_factory))
      end
    end
  end
end
