# frozen_string_literal: true

module Boto
  class Endpoint
    # The answer of an endpoint that redirects: the path the client goes to and the status that says so. Built by
    # redirect_to; the checks run here too, so a Redirect cannot carry an unsafe location or an unknown status.
    Redirect = Data.define(:location, :status) do
      def initialize(location:, status:)
        super(location: Redirect.checked_location(location), status: Redirect.checked_status(status))
      end

      def self.checked_status(status)
        return status if status.is_a?(Integer) && REDIRECT_STATUSES.include?(status)

        raise ArgumentError, format(REDIRECT_STATUS_MESSAGE, value: status.inspect)
      end

      def self.checked_location(location)
        return -location if path?(location)

        raise ArgumentError, format(REDIRECT_LOCATION_MESSAGE, value: location.inspect)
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
