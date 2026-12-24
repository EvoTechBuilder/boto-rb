# frozen_string_literal: true

module Boto
  class Job
    # Raised when a job ends with a failed Result. `code` is what discard_on and retry_on match.
    class Failed < Boto::Jobs::Error
      attr_reader :code

      def initialize(failure)
        @code = failure.code
        super(failure.message || failure.code.to_s)
      end
    end
  end
end
