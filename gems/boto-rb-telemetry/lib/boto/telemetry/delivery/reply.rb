# frozen_string_literal: true

require "json"

module Boto
  module Telemetry
    module Delivery
      # The body the panel answers a batch with. Only its "actions" list matters to the telemetry: the jobs decide
      # what to do with each action. A reply that is not one is ignored; it never costs the next batch.
      module Reply
        SUCCESS = 200..299
        MAX_BYTES = 64 * 1024
        ACTIONS_KEY = "actions"
        FAILED_MESSAGE = "boto telemetry: panel actions failed (%<error>s)"

        # Raised inside the read to close the connection instead of pulling in the rest of a big body.
        class TooLarge < StandardError; end

        module_function

        # The body of a 2xx reply, read up to MAX_BYTES; nil for any other status or a body too big.
        def read(response)
          return unless SUCCESS.cover?(response.code.to_i)

          body = +"".b
          response.read_body do |chunk|
            body << chunk
            raise TooLarge if body.bytesize > MAX_BYTES
          end
          body
        end

        # The actions of a reply body (a String) or of a reply already parsed (a Hash), or nil.
        def from_body(body)
          return if body.nil? || body.empty?

          from_hash(JSON.parse(body))
        rescue JSON::ParserError
          nil
        end

        def from_hash(value)
          return unless value.is_a?(Hash)

          list = value[ACTIONS_KEY]
          list if list.is_a?(Array) && !list.empty?
        end

        # Runs the handler with the actions, on the sender's thread. A failure is said, and the batch is not lost.
        def hand_over(actions, on_actions:, err:)
          return unless actions && on_actions

          on_actions.call(actions)
        rescue StandardError => e
          err.puts format(FAILED_MESSAGE, error: e.class)
        end
      end
    end
  end
end
