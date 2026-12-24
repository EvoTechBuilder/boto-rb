# frozen_string_literal: true

module Boto
  module PubSub
    # Private `publish` and `subscribe` for endpoints, operations and middlewares. They find the :pubsub plugin of
    # their own project, so the store is the one the solution shares.
    module Helpers
      SUBSCRIPTIONS_KEY = "boto.subscriptions"
      CHANNEL_MESSAGE = "pubsub channel must be a non-empty String or Symbol: %<channel>s"
      NOT_CONFIGURED_MESSAGE = "%<project>s has no :pubsub plugin: add plugin.use :pubsub in config/plugins.rb"
      TRANSACTION_MESSAGE = "publish cannot run inside a transaction: " \
                            "publish after the commit, or the subscribers see events that were rolled back"
      PUBLISH_FAILED_LOG = "pubsub: publish to %<channel>s failed: %<detail>s"

      private

      # Returns how many subscriptions took the message; 0 when the store was down and on_publish_error is :log.
      def publish(channel, event, data, id: nil)
        raise TransactionError, TRANSACTION_MESSAGE if inside_transaction?

        plugin = pub_sub_plugin
        payload = Boto::PubSub.encode(event, data, id)
        deliver(plugin, channel_name(channel), payload)
      end

      def subscribe(*channels)
        plugin = pub_sub_plugin
        names = channels.map { |channel| channel_name(channel) }
        subscription = plugin.store.subscribe(names, queue_size: subscription_queue_size)
        note_subscription(subscription)
        subscription
      end

      def deliver(plugin, channel, payload)
        plugin.store.publish(channel, payload)
      rescue Boto::PubSub::Unavailable => e
        raise if plugin.on_publish_error == :raise

        plugin.error_output.puts(format(PUBLISH_FAILED_LOG, channel:, detail: e.message))
        0
      end

      # The test transaction always rolls back and marks the fiber with TEST_TRANSACTION, so publish may run in it.
      def inside_transaction?
        mark = Fiber[Boto::Concurrency::TRANSACTION_KEY]
        mark && mark != Boto::Concurrency::TEST_TRANSACTION
      end

      def pub_sub_plugin
        project_context.plugin(:pubsub) || raise(NotConfigured, not_configured_message)
      end

      def not_configured_message = format(NOT_CONFIGURED_MESSAGE, project: project_context.name)

      def project_context = self.class.project_app

      def subscription_queue_size = project_context.streams.queue_size

      # Only an endpoint has a request env; the subscriptions it leaves open are closed when the response ends.
      def note_subscription(subscription)
        return unless respond_to?(:env)

        open = (env[SUBSCRIPTIONS_KEY] ||= [])
        # A long connection that moves between rooms would otherwise keep every subscription it ever opened.
        open.reject!(&:closed?)
        open << subscription
      end

      def channel_name(channel)
        valid = (channel.is_a?(String) || channel.is_a?(Symbol)) && !channel.to_s.empty?
        raise ArgumentError, format(CHANNEL_MESSAGE, channel: channel.inspect) unless valid

        channel.to_s
      end
    end
  end
end
