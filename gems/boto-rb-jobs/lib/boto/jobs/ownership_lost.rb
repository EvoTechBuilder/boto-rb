# frozen_string_literal: true

module Boto
  module Jobs
    # The job no longer owns what it tried to write: another process took it over, or it ended. Nothing was written.
    class OwnershipLost < Error; end
  end
end
