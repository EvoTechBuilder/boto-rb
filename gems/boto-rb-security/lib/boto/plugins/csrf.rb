# frozen_string_literal: true

require "rack"
require "securerandom"
require "uri"

module Boto
  module Plugins
    # Blocks state-changing requests (POST, PUT, PATCH, DELETE) that lack the session's CSRF token, or whose
    # Origin (or Referer) is another site. The token lives in the session and each page shows a masked copy,
    # as Rails and rack-protection do. It runs on the endpoint, because a global plugin cannot honor `skip`.
    class Csrf < Boto::Plugin
      scope :endpoint

      SESSION_KEY = "_csrf_token"
      SESSION_REASON_HEADER = "x-boto-csrf"
      SESSION_REASON = "session"
      TOKEN_BYTES = 32
      MASKED_BYTES = TOKEN_BYTES * 2
      HEADER = "HTTP_X_CSRF_TOKEN"
      FIELD = "authenticity_token"
      ORIGIN_HEADER = "HTTP_ORIGIN"
      REFERER_HEADER = "HTTP_REFERER"
      UNSAFE_METHODS = %w[POST PUT PATCH DELETE].freeze
      TOKEN_DETAIL = "invalid CSRF token"
      ORIGIN_DETAIL = "cross-site request"
      MISSING_SESSION = "csrf: declare plugin.use :sessions before :csrf in config/plugins.rb"
      RACK_INPUT = "rack.input"

      class << self
        # The masked token for a page. The session's token is created the first time a page asks for it.
        def token(env)
          session = session_of(env)
          session[SESSION_KEY] ||= encode(SecureRandom.random_bytes(TOKEN_BYTES))
          mask(decode(session[SESSION_KEY]))
        end

        # False when the session has no token yet, so a request cannot succeed before a page was rendered.
        def valid?(env, presented)
          expected = session_token(env)
          actual = unmask(presented)
          !expected.nil? && !actual.nil? && Rack::Utils.secure_compare(actual, expected)
        end

        # Whether the session holds a token: false when it is new, expired or was cleared.
        def session_token?(env) = !session_of(env)[SESSION_KEY].nil?

        private

        def session_token(env)
          encoded = session_of(env)[SESSION_KEY]
          encoded && decode(encoded)
        end

        def session_of(env)
          env[Sessions::SESSION_ENV] || raise(MISSING_SESSION)
        end

        # The one-time pad goes first, then the token XOR the pad: the same scheme as Rack::Protection.
        def mask(token)
          pad = SecureRandom.random_bytes(TOKEN_BYTES)
          encode(pad + xor(pad, token))
        end

        def unmask(masked)
          return unless masked.is_a?(String)

          bytes = decode(masked)
          return unless bytes.bytesize == MASKED_BYTES

          xor(bytes.byteslice(0, TOKEN_BYTES), bytes.byteslice(TOKEN_BYTES, TOKEN_BYTES))
        rescue ArgumentError
          nil
        end

        def xor(left, right)
          left.bytes.zip(right.bytes).map { |a, b| a ^ b }.pack("C*")
        end

        def encode(bytes) = [bytes].pack("m0").tr("+/", "-_")

        def decode(text) = text.tr("-_", "+/").unpack1("m0")
      end

      def call(env, app)
        return app.call(env) unless UNSAFE_METHODS.include?(env[Rack::REQUEST_METHOD])
        return token_refused(env) unless token_valid?(env)
        return forbidden(ORIGIN_DETAIL) if @origin_check && cross_site?(env)

        app.call(env)
      end

      # The multipart field is read under the project's `app.uploads max_size:`, as the endpoint would read it.
      def attach(app)
        @upload_max_size = app.upload_max_size
      end

      private

      def configure(origin_check: true)
        raise ArgumentError, "csrf: origin_check must be true or false" unless [true, false].include?(origin_check)

        @origin_check = origin_check
        @upload_max_size = Boto::Configuration::DEFAULT_UPLOAD_MAX_SIZE
      end

      def forbidden(detail) = Boto::Error::Forbidden.new(detail).to_response

      # A session with no token (expired or new) gets a header so the browser reloads the page through the login.
      def token_refused(env)
        response = forbidden(TOKEN_DETAIL)
        response[1][SESSION_REASON_HEADER] = SESSION_REASON unless self.class.session_token?(env)
        response
      end

      def token_valid?(env)
        self.class.valid?(env, presented_token(env))
      end

      # The header wins; the form field serves plain HTML forms (urlencoded or multipart).
      def presented_token(env)
        env[HEADER] || form_token(env)
      end

      # Each form goes through Boto's own size limit, never Rack's (10 GiB of tempfiles for multipart), so a
      # request without a token cannot fill the disk before its 403.
      def form_token(env)
        content_type = env["CONTENT_TYPE"]
        return Boto::FormBody.parse(env)[FIELD] if Boto::FormBody.form_content_type?(content_type)
        return unless multipart?(content_type)

        raise Boto::Error::PayloadTooLarge if env["CONTENT_LENGTH"].to_i > @upload_max_size

        env[RACK_INPUT] = Boto::MultipartBody::LimitedInput.new(env[RACK_INPUT], @upload_max_size)
        Rack::Request.new(env).POST[FIELD]
      rescue Rack::BadRequest, EOFError
        raise Boto::Error::BadRequest, Boto::MultipartBody::BAD_BODY_MESSAGE
      end

      def multipart?(content_type)
        content_type.to_s.partition(";").first.strip.downcase == Boto::MultipartBody::MEDIA_TYPE
      end

      # The Origin header is checked first; the Referer only when the browser sent no Origin.
      def cross_site?(env)
        candidate = env[ORIGIN_HEADER] || env[REFERER_HEADER]
        return false if candidate.nil?

        origin_of(candidate) != origin_of(Rack::Request.new(env).base_url)
      end

      def origin_of(url)
        uri = URI.parse(url)
        port = uri.port == uri.default_port ? nil : ":#{uri.port}"
        "#{uri.scheme}://#{uri.host}#{port}".downcase
      rescue URI::InvalidURIError
        nil
      end
    end
  end
end
