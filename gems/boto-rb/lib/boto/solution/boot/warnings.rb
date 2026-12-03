# frozen_string_literal: true

require "set"

module Boto
  class Boot
    # The messages of one boot go to the output given to Boot.new; #once writes a key's message only the first time.
    class Warnings
      def initialize(output)
        @output = output
        @keys = Set.new
      end

      def write(message)
        @output.puts(message)
      end

      def once(key, message)
        return if @keys.include?(key)

        @keys << key
        @output.puts(message)
      end
    end
  end
end
