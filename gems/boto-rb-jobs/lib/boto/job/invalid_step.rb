# frozen_string_literal: true

module Boto
  class Job
    # Raised when a step is declared without a reader or writer, or with a class of the wrong kind.
    class InvalidStep < Jobs::Error; end
  end
end
