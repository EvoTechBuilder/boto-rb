# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # A batch instance as the table holds it: its job, the run that writes its steps, and its status.
      class Instance < Data.define(:id, :job, :run, :status, :job_id)
        COLUMNS = %i[id job run status job_id].freeze
        RUNNING = "running"
        COMPLETED = "completed"
        FAILED = "failed"

        def self.from_row(columns, values) = new(**columns.zip(values).to_h)
      end
    end
  end
end
