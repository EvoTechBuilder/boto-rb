# frozen_string_literal: true

module Boto
  class Job
    # Writes one chunk of items, in the order they were read.
    class ItemWriter
      include BatchPart

      def write(_items) = must_implement(:write)
    end
  end
end
