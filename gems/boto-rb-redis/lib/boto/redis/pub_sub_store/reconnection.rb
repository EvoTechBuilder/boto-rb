# frozen_string_literal: true

module Boto
  module Redis
    class PubSubStore
      # The reader's loop: it reads until the connection drops, then waits out the backoff and opens a new one.
      # Included in PubSubStore, because it works on the store's connection state and its drain signal.
      module Reconnection
        private

        def read_forever(subscriber)
          while subscriber
            read_events(subscriber)
            subscriber = reconnect
          end
        end

        def read_events(subscriber)
          loop { deliver(subscriber.next_event) }
        rescue ::RedisClient::Error
          lose_connection(subscriber)
        end

        def lose_connection(subscriber)
          # stop releases the connection on purpose; that is not a loss.
          return unless subscriber.equal?(@subscriber)

          release(subscriber)
          close_all(:pubsub)
        end

        # Returns the new connection, or nil once the store drains. Subscriptions are not restored: their
        # clients see :pubsub and subscribe again.
        def reconnect
          @backoff.reset
          until draining?
            @drain_signal.pop(timeout: @backoff.next_delay)
            subscriber = try_open unless draining?
            return take_over(subscriber) if subscriber
          end
          nil
        end

        def try_open
          open_subscriber
        rescue PubSub::Unavailable
          nil
        end

        # A connection opened while draining would outlive stop, so it is closed here.
        def take_over(subscriber)
          return adopt(subscriber) unless draining?

          subscriber.close
          nil
        end
      end
    end
  end
end
