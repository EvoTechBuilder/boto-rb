# frozen_string_literal: true

module Boto
  module WebSocket
    # One event in either direction: `data` is an instance of the declared schema, `id` is the cursor or nil.
    class Message < Data.define(:event, :data, :id)
      MAX_ID_BYTES = 256

      def self.valid_id?(id)
        return true if id.nil? || id.is_a?(Integer)

        id.is_a?(String) && id.bytesize <= MAX_ID_BYTES
      end

      # Same cursor rule as the SSE stream: an id at or below `after` was already delivered.
      def self.after_cursor?(id, after)
        after.is_a?(Integer) && id.is_a?(Integer) && id <= after
      end
    end
  end
end
