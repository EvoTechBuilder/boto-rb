# frozen_string_literal: true

module Boto
  class Plugin
    # Chains plugins around an inner app. The first plugin is the outermost one.
    # Lifecycle-only plugins (no #call of their own, e.g. :database) are left out, so they cost nothing per request.
    module Stack
      # With on_error, the app each plugin calls answers its errors (see Boto::ErrorBoundary); without it, they go up.
      def self.build(plugins, inner, on_error: nil)
        active = plugins.select(&:handles_requests?)
        return inner if active.empty?

        bounded = ErrorBoundary.wrap(inner, on_error)
        active.reverse.reduce(bounded) { |app, plugin| ErrorBoundary.wrap(wrap(plugin, app), on_error) }
      end

      def self.wrap(plugin, app)
        ->(env) { plugin.call(env, app) }
      end
      private_class_method :wrap
    end
  end
end
