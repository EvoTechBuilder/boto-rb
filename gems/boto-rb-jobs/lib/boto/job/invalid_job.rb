# frozen_string_literal: true

module Boto
  class Job
    # Raised when a job mixes its own perform with steps, or declares neither, or declares a step twice.
    class InvalidJob < Jobs::Error; end
  end
end
