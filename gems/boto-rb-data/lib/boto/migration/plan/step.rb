# frozen_string_literal: true

module Boto
  module Migration
    class Plan
      # One schema change; up and down receive the database. A nil down makes the step irreversible.
      Step = Data.define(:description, :up, :down) do
        def reversible? = !down.nil?
      end
    end
  end
end
