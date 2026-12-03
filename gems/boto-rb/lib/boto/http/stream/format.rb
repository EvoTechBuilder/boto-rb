# frozen_string_literal: true

module Boto
  class Stream
    # SSE wire format (HTML spec). Every frame is one String, written in a single call.
    module Format
      HEARTBEAT = ":\n\n"
      # data: null is required: a spec event without data is never dispatched.
      END_EVENT = "event: boto.end\ndata: null\n\n"

      module_function

      def retry_frame(milliseconds) = "retry: #{milliseconds}\n\n"

      def event_frame(name, json, id)
        head = id.nil? ? "" : "id: #{id}\n"
        "#{head}event: #{name}\ndata: #{json}\n\n"
      end

      def valid_id?(id)
        return true if id.nil? || id.is_a?(Integer)
        return false unless id.is_a?(String)

        id.bytesize <= LastEventId::MAX_BYTES && !id.b.match?(LastEventId::FORBIDDEN_BYTES)
      end
    end
  end
end
