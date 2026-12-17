# frozen_string_literal: true

module Boto
  class Repository
    # Cuts the items of a bulk write (rows or ids) into batches that fit the bind limit of one statement. The limit
    # comes in as an argument, so a test can run with a small one.
    module Batches
      module_function

      # Each batch is an Array of items; a batch has at most max_binds / width items, width being the binds per item.
      def plan(items, width:, max_binds:)
        items.each_slice(items_per_batch(width, max_binds)).to_a
      end

      # An item wider than the limit cannot go in one statement, so it is refused here, not by the database.
      def items_per_batch(width, max_binds)
        raise ArgumentError, "an item takes #{width} binds, the dialect takes at most #{max_binds}" if width > max_binds

        max_binds / width
      end
    end
  end
end
