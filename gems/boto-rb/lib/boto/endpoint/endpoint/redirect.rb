# frozen_string_literal: true

module Boto
  class Endpoint
    # The answer of an endpoint that redirects: the location the client goes to and the status that says so. Built by
    # redirect_to; the checks run here too, so a Redirect cannot carry an unsafe location or an unknown status.
    # external is true when the location came from an object (boto_redirect_location): it is sent as it is, without
    # the SCRIPT_NAME that a path of this site gets.
    Redirect = Data.define(:location, :status, :external) do
      def initialize(location:, status:)
        external = location.respond_to?(:boto_redirect_location)
        super(location: Redirect.checked_location(location, external), status: Redirect.checked_status(status),
              external: external)
      end

      def self.checked_status(status)
        return status if status.is_a?(Integer) && REDIRECT_STATUSES.include?(status)

        raise ArgumentError, format(REDIRECT_STATUS_MESSAGE, value: status.inspect)
      end

      def self.checked_location(location, external)
        return checked_external(location.boto_redirect_location) if external
        return -location if path?(location)

        raise ArgumentError, format(REDIRECT_LOCATION_MESSAGE, value: location.inspect)
      end

      # The object decides which URL is allowed (ExternalUrl); here only what would break the Location header is
      # refused.
      def self.checked_external(url)
        return -url if url.is_a?(String) && !REDIRECT_CONTROL_PATTERN.match?(url)

        raise ArgumentError, format(REDIRECT_EXTERNAL_MESSAGE, value: url.inspect)
      end

      # A path of this site only: a protocol-relative or backslash prefix leaves the site, and a control character
      # would split the Location header.
      def self.path?(location)
        location.is_a?(String) && location.start_with?("/") && !location.start_with?(*REDIRECT_UNSAFE_PREFIXES) &&
          !REDIRECT_CONTROL_PATTERN.match?(location)
      end
    end
  end
end
