# frozen_string_literal: true

module Boto
  class App
    # Starts, drains and stops the plugins of an app. The :auth instances built by endpoints count as plugins too.
    class PluginLifecycle
      def initialize(global_plugins:, endpoint_plugins:, auth_by_endpoint:, log_error:)
        @global_plugins = global_plugins
        @endpoint_plugins = endpoint_plugins
        @auth_by_endpoint = auth_by_endpoint
        @log_error = log_error
      end

      # Every plugin the app runs at boot and shutdown: the declared ones plus the :auth instances of endpoints.
      def plugins
        declared = @global_plugins + @endpoint_plugins
        declared + extra_auth_plugins(declared)
      end

      # Idempotent. A plugin that fails to start stops the ones already started, then the boot fails.
      def start(app)
        return if @started_plugins

        @started_plugins = []
        lifecycle = plugins
        lifecycle.each { |plugin| plugin.attach(app) }
        lifecycle.each { |plugin| start_plugin(plugin) }
      end

      # Idempotent. Tells every plugin the app is draining (shutdown in progress); requests are not touched.
      def drain!
        return if @draining

        @draining = true
        plugins.each(&:drain)
      end

      # Idempotent. Stops the started plugins in reverse order; a failing stop is logged, not raised.
      def stop
        return unless @started_plugins

        @started_plugins.reverse_each { |plugin| stop_plugin(plugin) }
        @started_plugins = nil
      end

      private

      def start_plugin(plugin)
        plugin.start
        @started_plugins << plugin
      rescue StandardError => e
        stop
        raise BootError, "plugin :#{plugin.class.plugin_name} failed to start: #{e.class}: #{e.message}"
      end

      def stop_plugin(plugin)
        plugin.stop
      rescue StandardError => e
        @log_error.call(e)
      end

      # The :auth instances built by `authenticate` are not in the plugin lists, so they are started here.
      def extra_auth_plugins(declared)
        @auth_by_endpoint.values.compact.uniq(&:object_id).reject do |auth|
          declared.any? { |plugin| plugin.equal?(auth) }
        end
      end
    end
  end
end
