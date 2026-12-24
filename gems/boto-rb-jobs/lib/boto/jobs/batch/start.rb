# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # What a start decided (:run, :resume, :already_completed or :already_running) and the instance it left.
      Start = Data.define(:decision, :instance)
    end
  end
end
