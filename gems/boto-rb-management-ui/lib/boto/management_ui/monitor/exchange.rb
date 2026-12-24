# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      # What the ingest and the in-process receiver do with a checked batch: store it, then answer with the panel's
      # requests for its service. Only a batch whose process runs them (takes_actions) and accepts them (panel_actions)
      # gets requests; nil means an empty reply.
      class Exchange
        def initialize(store:)
          @store = store
        end

        def receive(batch, received_at:)
          @store.ingest(batch, received_at:)
          actions = takes_actions?(batch) ? @store.take_job_actions(batch["service"], now: received_at) : []
          return nil if actions.empty?

          { "actions" => actions.map { |action| action.slice("id", "job_id", "action", "user") } }
        end

        private

        def takes_actions?(batch)
          jobs = batch["jobs"]
          !jobs.nil? && jobs["takes_actions"] && jobs["panel_actions"]
        end
      end
    end
  end
end
