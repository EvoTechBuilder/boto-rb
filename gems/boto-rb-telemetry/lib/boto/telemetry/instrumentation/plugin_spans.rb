# frozen_string_literal: true

module Boto
  module Telemetry
    module Instrumentation
      # Adds a "plugin" span for each plugin that runs inside a traced request. The span lasts the plugin's own time:
      # the time spent in the app it calls (the rest of its chain) is taken out. Plugins outside the telemetry plugin
      # run before the request has a trace, so they get no span.
      module PluginSpans
        KIND = "plugin"

        module_function

        # Built once at boot. Without a trace, the request path is the plugin call itself.
        def wrap(plugin, app, clock: Tracing::Current::CLOCK)
          name = ":#{plugin.class.plugin_name}"

          lambda do |env|
            trace = Tracing::Current.trace
            trace ? record(trace, name, plugin, app, env, clock) : plugin.call(env, app)
          end
        end

        # The inner time lives in a local of this call, so concurrent fibers never share it.
        def record(trace, name, plugin, app, env, clock)
          inner = 0.0
          timed_app = lambda do |inner_env|
            inner_started = clock.call
            begin
              app.call(inner_env)
            ensure
              inner += clock.call - inner_started
            end
          end

          started = clock.call
          begin
            plugin.call(env, timed_app)
          ensure
            # add_span takes the end of the span, so the inner time is moved out of the end.
            trace.add_span(KIND, name, started, clock.call - inner)
          end
        end
      end
    end
  end
end
