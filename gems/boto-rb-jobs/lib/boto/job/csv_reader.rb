# frozen_string_literal: true

require "csv"
require "digest/sha2"

module Boto
  class Job
    # Reads a CSV source one record at a time, in constant memory.
    # A record is a Hash of texts with headers, or an Array without them.
    class CsvReader < ItemReader
      DEFAULT_OPTIONS = { headers: true, skip_blanks: true }.freeze
      HEADER_SEPARATOR = "\0"
      CHANGED_MESSAGE = "the source changed before the checkpoint: records already read are different or missing"

      class << self
        def csv(**options)
          @csv_options = DEFAULT_OPTIONS.merge(options).freeze
        end

        def csv_options
          return @csv_options if @csv_options

          superclass.respond_to?(:csv_options) ? superclass.csv_options : DEFAULT_OPTIONS
        end
      end

      def source = must_implement(:source)

      def open(checkpoint)
        @io = source
        @csv = CSV.new(@io, **self.class.csv_options)
        @rows = 0
        @digest = Digest::SHA256.new
        skip_consumed(checkpoint) unless checkpoint.nil?
      end

      def read
        row = next_row
        return nil if row.nil?

        row.is_a?(CSV::Row) ? row.to_h : row
      end

      # The digest covers the header and the raw text of each record, not the bytes the CSV parser buffered ahead.
      def checkpoint = @digest && { "rows" => @rows, "digest" => @digest.hexdigest }

      def close = @io&.close

      private

      def next_row
        row = @csv.shift
        return nil if row.nil?

        @digest << row.headers.join(HEADER_SEPARATOR) if @rows.zero? && row.is_a?(CSV::Row)
        @digest << @csv.line
        @rows += 1
        row
      end

      def skip_consumed(checkpoint)
        checkpoint.fetch("rows").times do
          raise SourceChanged, CHANGED_MESSAGE if next_row.nil?
        end
        raise SourceChanged, CHANGED_MESSAGE unless @digest.hexdigest == checkpoint.fetch("digest")
      end
    end
  end
end
