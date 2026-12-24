# frozen_string_literal: true

module Boto
  class Endpoint
    module Dsl
      # The WebSocket of an endpoint: the events it receives and the events it sends. Exclusive with events, returns,
      # body, status and redirects.
      module Socket
        def socket(receives:, sends: {})
          raise ArgumentError, SOCKET_DUPLICATE_MESSAGE if socket?
          raise ArgumentError, SOCKET_CONFLICT_MESSAGE if socket_conflict?
          raise ArgumentError, SOCKET_RECEIVES_MESSAGE unless receives.is_a?(Hash) && !receives.empty?
          raise ArgumentError, SOCKET_SENDS_MESSAGE unless sends.is_a?(Hash)

          @socket_contract = Boto::WebSocket::Contract.new(receives: declare_socket_events(receives),
                                                           sends: declare_socket_events(sends))
        end

        def socket?
          !@socket_contract.nil?
        end

        def socket_contract
          @socket_contract
        end

        private

        def socket_conflict?
          events? || return_schema || body_schema || @status || redirects?
        end

        def declare_socket_events(events)
          declared = events.to_h { |name, schema| declare_event(name, schema) }
          raise ArgumentError, SOCKET_DUPLICATE_EVENT_MESSAGE if declared.size != events.size

          declared.freeze
        end
      end
    end
  end
end
