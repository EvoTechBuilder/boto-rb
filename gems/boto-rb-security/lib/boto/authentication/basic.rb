# frozen_string_literal: true

module Boto
  class Authentication
    # Checks HTTP Basic credentials against a Hash of user => password, unless a subclass overrides #authenticate.
    # A client with max_failures wrong passwords in a minute gets 429 before #authenticate runs (a scrypt check there
    # costs tens of milliseconds of CPU); false turns the limit off.
    class Basic < Authentication
      DEFAULT_REALM = "Boto"
      PREFIX = "Basic "
      # Compared when the user is unknown, so a miss takes about as long as a wrong password.
      DUMMY_PASSWORD = "boto-unknown-user"
      SECURITY_SCHEME = { "type" => "http", "scheme" => "basic" }.freeze
      # Used until attach gives the app's rule: the private networks are trusted, as in the throttle's own default.
      PRIVATE_CLIENT_IP = Boto::ClientIp.new(trusted_proxies: Boto::ClientIp::PRIVATE_NETWORKS)

      def call(env)
        load!
        user, password = decode(env[AUTHORIZATION])
        return unless password

        refuse_throttled!(env)
        authenticate(user, password).tap { @throttle&.failed(env) if it.nil? }
      end

      def error_statuses = @throttle ? [Boto::Error::TooManyRequests::STATUS] : []

      # Counts the failures by the app's client IP rule (app.trusted_proxies), which only exists once the app does.
      def attach(app)
        return unless app.respond_to?(:client_ip) && app.client_ip

        @throttle = build_throttle(@max_failures, app.client_ip)
      end

      def authenticate(user, password)
        matched = secure_compare(password, @credentials.fetch(user, DUMMY_PASSWORD))
        { user: user }.freeze if matched && @credentials.key?(user)
      end

      private

      def configure(credentials: nil, realm: DEFAULT_REALM, max_failures: Boto::Security::LoginThrottle::LIMIT)
        @credentials_source = credentials
        @max_failures = max_failures
        @throttle = build_throttle(max_failures)
        @challenge = %(Basic realm="#{realm}").freeze
        @security_scheme = SECURITY_SCHEME
      end

      def build_throttle(max_failures, client_ip = PRIVATE_CLIENT_IP)
        return if max_failures == false
        unless max_failures.is_a?(Integer) && max_failures.positive?
          raise ArgumentError, "basic: max_failures must be a positive Integer or false, got #{max_failures.inspect}"
        end

        Boto::Security::LoginThrottle.new(limit: max_failures, client_ip: client_ip)
      end

      def refuse_throttled!(env)
        retry_after = @throttle&.retry_after(env)
        raise Boto::Error::TooManyRequests, retry_after if retry_after
      end

      def load_secrets
        @credentials = credentials_option(@credentials_source)
      end

      def credentials_option(credentials)
        return if credentials.nil? && !default_authenticate?(Basic)

        validate(Boto::Security::Secrets.resolve(credentials))
      end

      def decode(header)
        return unless header&.start_with?(PREFIX)

        # split needs binary input: it raises on invalid UTF-8 bytes sent by a client
        header.delete_prefix(PREFIX).unpack1("m").split(":", 2).map { |part| part.force_encoding(Encoding::UTF_8) }
      end

      def validate(credentials)
        valid = credentials.is_a?(Hash) && !credentials.empty? &&
                credentials.all? { |user, password| user.is_a?(String) && password.is_a?(String) && !password.empty? }
        raise ArgumentError, "credentials must be a non-empty Hash of user => password" unless valid

        Boto::Security::Secrets.frozen_copy(credentials)
      end
    end
  end
end
