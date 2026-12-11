# frozen_string_literal: true

module Boto
  module Telemetry
    module Instrumentation
      # Adds a "plugin" span for each plugin that runs inside a traced request, Rack middlewares included. The span lasts
      # the plugin's own time: the time spent in the app it calls (the rest of its chain) is taken out. Plugins outside
      # the telemetry plugin run before the request has a trace, so they get no span.
      module PluginSpans
        KIND = "plugin"
        # Thread#[] is fiber-local, so a Rack middleware's inner time never mixes with another fiber's.
        INNER_KEY = :boto_telemetry_rack_inner

        module_function

        # Built once at boot. Without a trace, the request path is the plugin call itself.
        def wrap(plugin, app, clock: Tracing::Current::CLOCK)
          return wrap_rack(plugin, app, clock: clock) if plugin.is_a?(Boto::Plugin::RackMiddleware)

          name = ":#{plugin.class.plugin_name}"

          lambda do |env|
            trace = Tracing::Current.trace
            trace ? record(trace, name, plugin, app, env, clock) : plugin.call(env, app)
          end
        end

        # The middleware is built once, so its inner time cannot sit in a local of the request: it goes to INNER_KEY.
        # Outside a span that key is nil, so the timed app adds nothing.
        def wrap_rack(plugin, app, clock:)
          middleware = plugin.build(timed_rack_app(app, clock))
          name = plugin.middleware_name

          lambda do |env|
            trace = Tracing::Current.trace
            trace ? record_rack(trace, name, middleware, env, clock) : middleware.call(env)
          end
        end

        def timed_rack_app(app, clock)
          lambda do |env|
            started = clock.call
            begin
              app.call(env)
            ensure
              add_rack_inner(clock.call - started)
            end
          end
        end

        def add_rack_inner(seconds)
          inner = Thread.current[INNER_KEY]
          Thread.current[INNER_KEY] = inner + seconds if inner
        end

        # The previous value is restored, so a Rack middleware nested in another one leaves the outer count intact.
        def record_rack(trace, name, middleware, env, clock)
          previous = Thread.current[INNER_KEY]
          Thread.current[INNER_KEY] = 0.0
          started = clock.call
          begin
            middleware.call(env)
          ensure
            inner = Thread.current[INNER_KEY]
            Thread.current[INNER_KEY] = previous
            trace.add_span(KIND, name, started, clock.call - inner)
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
