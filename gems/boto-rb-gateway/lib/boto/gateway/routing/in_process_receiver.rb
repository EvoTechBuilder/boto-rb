# frozen_string_literal: true

module Boto
  module Gateway
    module Routing
      # Receives the batches the agent hands over in development, without HTTP. It checks them like the ingest does,
      # so the store only ever gets a validated batch.
      class InProcessReceiver
        def initialize(store:)
          @store = store
        end

        def ingest(batch, received_at:)
          @store.ingest(Boto::ManagementUi::Monitor::BatchSchema.validate(batch), received_at:)
        end
      end
    end
  end
end
