# frozen_string_literal: true

module Boto
  module OAuth2
    # Base of a provider's profile: the project subclasses it, declares the issuer and the hosts, and implements call,
    # which turns an access token into the identity. get reaches only the declared hosts, through the HTTP client the
    # boot built for this profile.
    class Profile
      NO_HOSTS = [].freeze
      AUTHORIZATION = "authorization"
      BEARER_PREFIX = "Bearer "
      SUCCESS_STATUSES = (200..299)
      SUBJECT_KEY = :subject
      NOT_IMPLEMENTED = "%<name>s must implement call(token)"
      NOT_A_HASH = "profile must return a Hash"
      UNKNOWN_SUBJECT = "profile returned no subject"
      FAILED_REQUEST = "profile request failed (status %<status>d)"

      class << self
        def issuer(value = nil)
          return @issuer if value.nil?

          @issuer = value.freeze
        end

        def hosts(*names)
          return @hosts || NO_HOSTS if names.empty?

          @hosts = names.map { |name| name.to_s.freeze }.freeze
        end
      end

      def initialize(http:)
        @http = http
      end

      def issuer = self.class.issuer

      # The identity of the token's owner: what call returns, with the subject as a String.
      def identify(token)
        claims = call(token)
        raise LoginError, NOT_A_HASH unless claims.is_a?(Hash)

        claims.merge(SUBJECT_KEY => subject_of(claims))
      end

      def call(_token)
        raise NotImplementedError, format(NOT_IMPLEMENTED, name: self.class)
      end

      # The body is decoded as the HTTP client decodes it. An error status raises without the body, which can echo
      # the token.
      def get(url, token)
        response = @http.get(url, headers: { AUTHORIZATION => "#{BEARER_PREFIX}#{token}" })
        status = response.status
        raise LoginError, format(FAILED_REQUEST, status:) unless SUCCESS_STATUSES.cover?(status)

        response.body
      end

      private

      # Numeric ids are common in provider APIs, so an Integer is taken as its String form.
      def subject_of(claims)
        subject = claims[SUBJECT_KEY]
        value = subject.is_a?(Integer) ? subject.to_s : subject
        return value if value.is_a?(String) && !value.strip.empty?

        raise LoginError, UNKNOWN_SUBJECT
      end
    end
  end
end
