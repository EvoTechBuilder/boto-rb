# frozen_string_literal: true

module Boto
  module Jobs
    # Written as the error class of a job whose process died (OOM, kill -9) too many times, so nothing ran its end.
    class ProcessDied < StandardError; end
  end
end
