# frozen_string_literal: true

module Boto
  # Base of the authentication schemes. #call reads the protocol (header, format) and hands the extracted
  # data to #authenticate, the rule a project can override in a subclass.
  class Authentication
    AUTHORIZATION = "HTTP_AUTHORIZATION"
    BEARER_PREFIX = "Bearer "
    SECRET_OPTIONS = %i[secret public_key tokens credentials keys].freeze

    attr_reader :challenge, :security_scheme

    def initialize(**options)
      configure(**options)
      # Lambdas are read on start or on first use, so building the app (e.g. OpenAPI) needs no secrets.
      load! unless options.any? { |name, value| SECRET_OPTIONS.include?(name) && value.respond_to?(:call) }
    end

    # Reads the secrets once. Literals are already loaded by #initialize; the returned self allows chaining.
    def load!
      return self if @loaded

      load_secrets
      @loaded = true
      self
    end

    # Base form: the scheme gets the whole env, so a subclass with its own protocol overrides #call instead.
    def call(env) = authenticate(env)

    def authenticate(_env)
      raise NotImplementedError, "#{self.class} must implement #authenticate"
    end

    # The answer to a request without a principal. A scheme with a login page overrides it to redirect there.
    def unauthorized(_env) = Boto::Error::Unauthorized.new(challenge).to_response

    # Runs once at boot, when the app and its routes exist, for a scheme that checks them.
    def attach(_app) = nil

    private

    def configure = nil

    def load_secrets = nil

    def bearer_token(env)
      header = env[AUTHORIZATION]
      header.delete_prefix(BEARER_PREFIX) if header&.start_with?(BEARER_PREFIX)
    end

    def header(env, name) = env[rack_key(name)]

    def rack_key(name) = "HTTP_#{name.upcase.tr('-', '_')}"

    def secure_compare(given, expected) = Boto::Security::Secrets.equal?(given, expected)

    # Options of the scheme's default #authenticate are only required while the subclass keeps it.
    def default_authenticate?(scheme) = self.class.instance_method(:authenticate).owner == scheme
  end
end
