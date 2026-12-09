# frozen_string_literal: true

module Boto
  class Credentials
    # The credentials file exists but no master key was found. The boot still runs; the first read fails.
    class WithoutKey < Credentials
      def initialize(project:, message:)
        super({}, project:)
        @message = message
      end

      private

      def check_readable! = raise(MissingKey, @message)
    end
  end
end
