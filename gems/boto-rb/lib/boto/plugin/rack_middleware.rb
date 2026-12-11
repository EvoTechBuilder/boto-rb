# frozen_string_literal: true

module Boto
  class Plugin
    # A plain Rack middleware declared with plugin.rack. It is built once at boot; the Boto only calls #call(env) per request.
    class RackMiddleware < Boto::Plugin
      BUILD_MESSAGE = "plugin.rack %<name>s (%<location>s): %<reason>s"
      NOT_CALLABLE_REASON = "%<name>s instance does not respond to #call"

      scope :global

      attr_reader :middleware, :args, :options, :location

      def middleware_name = middleware.name || middleware.inspect

      def handles_requests? = true

      def build(app)
        instance = instantiate(app)
        return instance if instance.respond_to?(:call)

        raise ArgumentError, message(format(NOT_CALLABLE_REASON, name: middleware_name))
      end

      private

      def configure(middleware:, args: [], options: {}, block: nil, location: nil)
        @middleware = middleware
        @args = args.dup.freeze
        @options = options.dup.freeze
        @block = block
        @location = location
      end

      def instantiate(app)
        middleware.new(app, *args, **options, &@block)
      rescue StandardError => e
        raise ArgumentError, message(e.message)
      end

      def message(reason)
        format(BUILD_MESSAGE, name: middleware_name, location: location, reason: reason)
      end
    end
  end
end
