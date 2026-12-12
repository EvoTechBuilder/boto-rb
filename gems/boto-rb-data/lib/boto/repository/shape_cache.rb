# frozen_string_literal: true

module Boto
  class Repository
    # Statements by the shape of a call (the names of its columns, the order, the limit). A repository keeps one per
    # kind of statement. A shape past SIZE is compiled on each call and not kept, so an unbounded set of shapes
    # cannot grow the memory of a long-running process.
    class ShapeCache
      SIZE = 64

      def initialize(size: SIZE)
        @size = size
        @entries = {}
      end

      def fetch(key)
        @entries.fetch(key) do
          value = yield
          @entries[key] = value if @entries.size < @size
          value
        end
      end

      def size = @entries.size
    end
  end
end
