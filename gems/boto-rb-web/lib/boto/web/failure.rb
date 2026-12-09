# frozen_string_literal: true

module Boto
  module Web
    # The errors of a request as the status and the error envelope of the protocol.
    # Anything outside HANDLED is a bug, and it is not rescued here.
    module Failure
      # An endpoint that a reload or an action called and that failed: its status answers the request.
      HANDLED = [Boto::Error, Snapshot::Error, Boto::Types::Invalid, Boto::View::EndpointError].freeze

      module_function

      def response(error)
        status, reason, errors = describe(error)
        [status, Protocol.error(status, reason, errors)]
      end

      def describe(error)
        case error
        when Protocol::UnsupportedVersion then [400, "unsupported_version", []]
        when Dispatcher::UnknownAction then [400, "unknown_action", []]
        when Protocol::BadRequest then [400, "bad_request", []]
        when Snapshot::Invalid, Snapshot::ReadonlyViolation then [400, "invalid_snapshot", []]
        when Snapshot::Expired then [400, "expired", []]
        when Snapshot::InvalidInput, Boto::Types::Invalid then [422, "invalid_input", error.errors]
        else [error.status, "error", []]
        end
      end
    end
  end
end
