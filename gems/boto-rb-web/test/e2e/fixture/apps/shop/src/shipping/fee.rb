# frozen_string_literal: true

module Shop
  module Shipping
    # A constant call, outside the browser subset: a template that uses it renders its block on the server.
    class Fee
      BASE = 10

      def self.quote(count) = BASE + (count * 2)
    end
  end
end
