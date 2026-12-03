# frozen_string_literal: true

module Boto
  module Plugins
    # Lifecycle of the pub/sub store of a project. The Boot hands every :pubsub without store: the store of the
    # solution, so projects in one process share it. Without a Boot the plugin keeps a store of its own.
    # No #call: the plugin never handles requests, so the core leaves it out of every stack.
    class PubSub < Boto::Plugin
      ON_PUBLISH_ERRORS = %i[raise log].freeze
      DEFAULT_ON_PUBLISH_ERROR = :raise
      ON_PUBLISH_ERROR_MESSAGE = "pubsub: on_publish_error must be :raise or :log"
      HEALTH_CHECK = :pubsub

      attr_reader :store, :on_publish_error, :error_output

      def self.plugin_name = :pubsub

      def start = store.start

      def drain = store.drain

      def stop = store.stop

      # Only stores that report their availability get the check (the Redis store and the memory one do).
      def health_checks
        return NO_HEALTH_CHECKS unless store.respond_to?(:available?)

        { HEALTH_CHECK => -> { store.available? } }
      end

      private

      def configure(store: nil, on_publish_error: DEFAULT_ON_PUBLISH_ERROR, error_output: $stderr)
        raise ArgumentError, ON_PUBLISH_ERROR_MESSAGE unless ON_PUBLISH_ERRORS.include?(on_publish_error)

        @store = store || Boto::PubSub::MemoryStore.new
        @on_publish_error = on_publish_error
        @error_output = error_output
      end
    end
  end
end
