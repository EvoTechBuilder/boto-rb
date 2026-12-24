# frozen_string_literal: true

module Boto
  module Jobs
    # How one run of a claimed job ended: its status, the record, the seconds it ran and the error it kept, if any.
    Outcome = Data.define(:status, :record, :duration, :error)
  end
end
