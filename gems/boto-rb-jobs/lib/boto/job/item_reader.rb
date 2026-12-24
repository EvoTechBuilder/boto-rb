# frozen_string_literal: true

module Boto
  class Job
    # Reads the items of a batch one at a time. `checkpoint` is what `open` needs to resume after the last item read.
    class ItemReader
      include BatchPart

      def open(_checkpoint) = nil

      def read = must_implement(:read)

      def checkpoint = nil

      def close = nil
    end
  end
end
