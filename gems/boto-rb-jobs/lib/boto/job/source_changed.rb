# frozen_string_literal: true

module Boto
  class Job
    # Raised when a CSV source no longer has the records a checkpoint says were already consumed.
    class SourceChanged < Jobs::Error; end
  end
end
