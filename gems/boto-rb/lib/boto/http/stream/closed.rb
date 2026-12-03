# frozen_string_literal: true

module Boto
  class Stream
    # Unwinds the stream block once the writer closes. It is an Exception on purpose: a `rescue StandardError`
    # in the project's block must not keep a closed stream alive.
    class Closed < Exception # rubocop:disable Lint/InheritException
      attr_reader :reason

      def initialize(reason)
        @reason = reason
        super("stream closed: #{reason}")
      end
    end
  end
end
