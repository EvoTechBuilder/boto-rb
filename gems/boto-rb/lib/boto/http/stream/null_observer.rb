# frozen_string_literal: true

module Boto
  class Stream
    # The observer a stream uses when the app does not measure streams: every hook does nothing.
    module NullObserver
      module_function

      def opened(*); end
      def rejected(*); end
      def closed(*); end
      def event_sent(*); end
      def serialization_failed(*); end
      def write_failed(*); end
      def overflow(*); end
      def failed(*); end
    end
  end
end
