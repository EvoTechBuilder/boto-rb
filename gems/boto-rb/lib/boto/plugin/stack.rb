# frozen_string_literal: true

module Boto
  class Plugin
    # Chains plugins around an inner app. The first plugin is the outermost one.
    # Lifecycle-only plugins (no #call of their own, e.g. :database) are left out, so they cost nothing per request.
    module Stack
      # With on_error, the app each plugin calls answers its errors (see Boto::ErrorBoundary); without it, they go up.
      # With wrapper, each plugin runs through wrapper.wrap_plugin(plugin, app): an observer without global state.
      def self.build(plugins, inner, on_error: nil, wrapper: nil)
        active = plugins.select(&:handles_requests?)
        return inner if active.empty?

        bounded = ErrorBoundary.wrap(inner, on_error)
        active.reverse.reduce(bounded) do |app, plugin|
          ErrorBoundary.wrap(wrap(plugin, app, wrapper), on_error)
        end
      end

      # The wrapper itself runs plain: wrapping it would make it observe its own call.
      # A Rack middleware is built here, once at boot, and has no #call(env, app) for the wrapper to observe.
      def self.wrap(plugin, app, wrapper)
        return plugin.build(app) if plugin.is_a?(RackMiddleware)
        return wrapper.wrap_plugin(plugin, app) if wrapper && !plugin.equal?(wrapper)

        ->(env) { plugin.call(env, app) }
      end
      private_class_method :wrap
    end
  end
end
