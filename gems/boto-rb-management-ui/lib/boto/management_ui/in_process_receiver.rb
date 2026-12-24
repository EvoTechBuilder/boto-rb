# frozen_string_literal: true

module Boto
  module ManagementUi
    # Receives the batches the agent hands over in development, without HTTP. It checks them like the ingest does,
    # so the store only ever gets a validated batch. Returns the reply the ingest would send (a Hash, or nil).
    class InProcessReceiver
      def initialize(store:)
        @exchange = Boto::ManagementUi::Monitor::Exchange.new(store: store)
      end

      def ingest(batch, received_at:)
        @exchange.receive(Boto::ManagementUi::Monitor::BatchSchema.validate(batch), received_at:)
      end
    end
  end
end
