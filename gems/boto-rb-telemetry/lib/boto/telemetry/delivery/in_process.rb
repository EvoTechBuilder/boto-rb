# frozen_string_literal: true

module Boto
  module Telemetry
    module Delivery
      # Hands batches to the gateway without serializing them, when the gateway runs in the same development
      # process. The gateway registers itself; the agent calls deliver. Without a receiver, deliver does nothing.
      module InProcess
        LOCK = Thread::Mutex.new
        @receiver = nil

        class << self
          def register(receiver)
            LOCK.synchronize { @receiver = receiver }
          end

          def unregister(receiver)
            LOCK.synchronize { @receiver = nil if @receiver.equal?(receiver) }
          end

          def receiver
            LOCK.synchronize { @receiver }
          end

          def deliver(batch, received_at: Time.now)
            target = receiver
            target&.ingest(batch, received_at:)
          end
        end
      end
    end
  end
end
