# frozen_string_literal: true

module Boto
  module Orm
    # Shared by the adapters: the empty binds (one frozen Array, not one per call) and the row decoding.
    module Adapters
      EMPTY_BINDS = [].freeze

      # nil when no column has a decoder, so the rows go out exactly as the driver built them.
      def self.active_decoders(decoders)
        decoders if decoders&.any?
      end

      # One Array per row, the copy: the sqlite3 driver hands out frozen rows, so they cannot be decoded in place.
      def self.decode_row(row, decoders)
        values = row.dup
        # each_index, not each_with_index: the latter allocates an object per call.
        decoders.each_index do |index|
          decoder = decoders[index]
          next if decoder.nil? || values[index].nil?

          values[index] = decoder.call(values[index])
        end
        values
      end
    end
  end
end
