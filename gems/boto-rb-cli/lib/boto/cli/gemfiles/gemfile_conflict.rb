# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # Raised when the projects' Gemfiles cannot share one version of each gem. Its message lists every conflict.
      class GemfileConflict < Error; end
    end
  end
end
