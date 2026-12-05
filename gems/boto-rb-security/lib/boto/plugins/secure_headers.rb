# frozen_string_literal: true

module Boto
  module Plugins
    # Adds security headers to every response, 404 and errors included. The default CSP fits the views
    # runtime, which uses no eval and no inline script. A header the response already sets is kept.
    class SecureHeaders < Boto::Plugin
      scope :global

      CSP = "content-security-policy"
      FRAME_OPTIONS = "x-frame-options"
      CONTENT_TYPE_OPTIONS = "x-content-type-options"
      REFERRER_POLICY = "referrer-policy"
      OPENER_POLICY = "cross-origin-opener-policy"
      HSTS = "strict-transport-security"

      URL_SCHEME_ENV = "rack.url_scheme"
      FORWARDED_PROTO_ENV = "HTTP_X_FORWARDED_PROTO"
      HTTPS = "https"
      EMPTY_HASH = {}.freeze
      DIRECTIVE_SEPARATOR = "; "

      DEFAULT_CSP = {
        "default-src" => ["'self'"],
        "script-src" => ["'self'"],
        "style-src" => ["'self'"],
        "img-src" => ["'self'", "data:"],
        "font-src" => ["'self'"],
        "connect-src" => ["'self'"],
        "frame-ancestors" => ["'none'"],
        "base-uri" => ["'self'"],
        "form-action" => ["'self'"],
        "object-src" => ["'none'"]
      }.transform_values(&:freeze).freeze

      DEFAULT_FRAME_OPTIONS = "DENY"
      DEFAULT_REFERRER_POLICY = "strict-origin-when-cross-origin"
      NOSNIFF = "nosniff"
      SAME_ORIGIN = "same-origin"
      DEFAULT_HSTS = { max_age: 63_072_000, include_subdomains: true, preload: false }.freeze
      HSTS_KEYS = DEFAULT_HSTS.keys.freeze

      def call(env, app)
        status, headers, body = app.call(env)
        [status, with_security_headers(headers, env), body]
      end

      private

      def configure(csp: EMPTY_HASH, hsts: EMPTY_HASH, frame_options: DEFAULT_FRAME_OPTIONS,
                    referrer_policy: DEFAULT_REFERRER_POLICY)
        @headers = {
          CSP => csp_policy(csp),
          FRAME_OPTIONS => optional_string(frame_options, :frame_options),
          CONTENT_TYPE_OPTIONS => NOSNIFF,
          REFERRER_POLICY => optional_string(referrer_policy, :referrer_policy),
          OPENER_POLICY => SAME_ORIGIN
        }.compact.freeze
        hsts_value = hsts_header(hsts)
        @hsts = development? ? nil : hsts_value
      end

      def with_security_headers(headers, env)
        result = headers.frozen? ? headers.dup : headers
        @headers.each { |name, value| result[name] = value unless headers.key?(name) }
        result[HSTS] = @hsts if @hsts && !headers.key?(HSTS) && https?(env)
        result
      end

      def https?(env)
        env[URL_SCHEME_ENV] == HTTPS || env[FORWARDED_PROTO_ENV] == HTTPS
      end

      def csp_policy(csp)
        return if csp == false

        directives = merged_directives(csp).map { |name, sources| "#{name} #{sources.join(" ")}" }
        directives.join(DIRECTIVE_SEPARATOR).freeze
      end

      def merged_directives(overrides)
        raise ArgumentError, "secure_headers: csp must be a Hash or false" unless overrides.is_a?(Hash)

        overrides.each_with_object(DEFAULT_CSP.dup) do |(key, sources), directives|
          name = directive_name(key)
          if sources.nil?
            directives.delete(name)
          else
            directives[name] = directive_sources(name, sources)
          end
        end
      end

      def directive_name(key)
        return key.to_s.tr("_", "-") if key.is_a?(String) || key.is_a?(Symbol)

        raise ArgumentError, "secure_headers: csp directive names must be Strings or Symbols"
      end

      def directive_sources(name, value)
        sources = value.is_a?(String) ? [value] : value
        return sources.map { |source| source.dup.freeze }.freeze if valid_sources?(sources)

        raise ArgumentError, "secure_headers: csp #{name} must be a String or a non-empty Array of Strings"
      end

      def valid_sources?(sources)
        sources.is_a?(Array) && !sources.empty? && sources.all?(String)
      end

      def hsts_header(hsts)
        return if hsts == false

        options = hsts_options(hsts)
        directives = ["max-age=#{options[:max_age]}"]
        directives << "includeSubDomains" if options[:include_subdomains]
        directives << "preload" if options[:preload]
        directives.join(DIRECTIVE_SEPARATOR).freeze
      end

      def hsts_options(hsts)
        raise ArgumentError, "secure_headers: hsts must be a Hash or false" unless hsts.is_a?(Hash)

        unknown = hsts.keys - HSTS_KEYS
        raise ArgumentError, "secure_headers: unknown hsts option #{unknown.first.inspect}" unless unknown.empty?

        options = DEFAULT_HSTS.merge(hsts)
        validate_max_age!(options[:max_age])
        validate_flag!(options[:include_subdomains], :include_subdomains)
        validate_flag!(options[:preload], :preload)
        options
      end

      def validate_max_age!(max_age)
        return if max_age.is_a?(Integer) && max_age >= 0

        raise ArgumentError, "secure_headers: hsts max_age must be a non-negative Integer"
      end

      def validate_flag!(value, name)
        return if [true, false].include?(value)

        raise ArgumentError, "secure_headers: hsts #{name} must be true or false"
      end

      def optional_string(value, name)
        return if value == false
        return value.dup.freeze if value.is_a?(String)

        raise ArgumentError, "secure_headers: #{name} must be a String or false"
      end
    end
  end
end
