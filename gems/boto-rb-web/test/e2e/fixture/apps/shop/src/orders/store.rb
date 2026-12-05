# frozen_string_literal: true

module Shop
  module Orders
    # The orders of the fixture, in memory. The mutex lets the request threads and the operations share them.
    class Store
      def self.shared = @shared ||= new

      def initialize
        @orders = []
        @next_id = 1
        @mutex = Mutex.new
      end

      def all = @mutex.synchronize { @orders.dup }

      def add = @mutex.synchronize { append }

      def seed(count) = @mutex.synchronize { count.times { append } }

      def remove_first = @mutex.synchronize { @orders.shift }

      def reverse! = @mutex.synchronize { @orders.reverse! }

      private

      def append
        @orders << Order.new(@next_id, format("P-%03d", @next_id))
        @next_id += 1
      end
    end
  end
end
