# frozen_string_literal: true

module Boto
  class App
    # Boot only: builds the Entry of an endpoint, with its guard, its form files and the plugin and middleware stacks
    # that wrap its run. The stacks call back into the app through `runner` and `on_error`.
    class EntryBuilder
      # sockets: the WebSocket settings of the project; its origins are checked before the plugins of a socket endpoint.
      def initialize(endpoint_plugins:, env_name:, env:, file_types:, plugin_wrapper:, on_error:, runner:,
                     sockets: Configuration::Sockets::DEFAULTS)
        @endpoint_plugins = endpoint_plugins
        @env_name = env_name
        @env = env
        @file_types = file_types
        @plugin_wrapper = plugin_wrapper
        @on_error = on_error
        @runner = runner
        @entrance = WebSocket::Entrance.new(sockets.origins)
      end

      # view: the responder of an HTML answer (Builder#attach_view), nil unless the app attached one.
      def entry_for(endpoint, plugins, route, deprecation, view: nil)
        needs_query = needs_query?(endpoint)
        base = Entry.new(
          endpoint: endpoint, status: endpoint.default_status,
          needs_input: needs_query || !endpoint.body_schema.nil?, needs_query: needs_query,
          body_schema: endpoint.body_schema, return_schema: endpoint.return_schema,
          returns_list: endpoint.returns_list?, handler: nil, deprecation: deprecation,
          form_files: form_files_for(endpoint), route: route.last.freeze,
          guard: guard_for(endpoint, plugins), events: endpoint.events? ? endpoint.event_schemas : nil,
          view: view, form_body: endpoint.form_body?, socket: endpoint.socket? ? endpoint.socket_contract : nil
        )
        return base.with(handler: socket_handler(endpoint, plugins, base)) if endpoint.socket?
        return base if plugins.empty? && endpoint.middlewares.empty?

        base.with(handler: endpoint_stack(endpoint, plugins, base))
      end

      # [key, resolved patterns, list?] per file field, or nil when the endpoint takes no files.
      def form_files_for(endpoint)
        schema = endpoint.body_schema
        return nil unless schema&.form_file?

        schema.form_file_fields.map { |key, types, list| [key, @file_types.resolve(types), list] }.freeze
      end

      private

      def needs_query?(endpoint)
        !(endpoint.params.names - endpoint.path_param_names).empty?
      end

      def guard_for(endpoint, plugins)
        guard = authorization_guard(endpoint, plugins)
        endpoint.socket? ? @entrance.wrap_guard(guard) : guard
      end

      # Built at boot; endpoints with neither rate_limit nor authorize get nil and pay one nil test per request.
      def authorization_guard(endpoint, plugins)
        return nil unless endpoint.authorization || endpoint.rate_limit_rule
        if endpoint.authorization && plugins.none? { |plugin| auth?(plugin) }
          raise ArgumentError, AUTHORIZE_AUTH_MESSAGE
        end

        Guard.new(
          limiter: rate_limiter_for(endpoint), key_reader: key_reader_for(endpoint),
          block: endpoint.authorization, keys: endpoint.authorization_keys
        )
      end

      def auth?(plugin)
        plugin.class.plugin_name == AUTH_PLUGIN
      end

      def rate_limiter_for(endpoint)
        rule = endpoint.rate_limit_rule
        return nil unless rule

        rate_limit_plugin(rule).endpoint_limiter(limit: rule.limit, period: rule.period, scope: endpoint.name)
      end

      # The project's :rate_limit shares its store; without one, the endpoint gets a plugin with a store of its own.
      def rate_limit_plugin(rule)
        @endpoint_plugins.find { |plugin| plugin.class.plugin_name == RATE_LIMIT_PLUGIN } || standalone_rate_limit(rule)
      end

      def standalone_rate_limit(rule)
        Configuration.new(env_name: @env_name, env: @env)
                     .declare_plugin(RATE_LIMIT_PLUGIN, limit: rule.limit, period: rule.period)
                     .plugin(RATE_LIMIT_PLUGIN)
      end

      # Resolved at boot, so a request only calls a lambda. A nil or empty key reaches the limiter as "".
      def key_reader_for(endpoint)
        rule = endpoint.rate_limit_rule
        return nil unless rule
        return rule.key if rule.key.respond_to?(:call)
        return ->(args) { args[rule.key] } if endpoint.params.names.include?(rule.key)

        reader = endpoint.body_schema.instance_method(rule.key)
        ->(args) { reader.bind_call(args[:body]) }
      end

      # The endpoint plugins wrap its middlewares, which wrap the endpoint run.
      def endpoint_stack(endpoint, plugins, entry)
        inner = Boto::Middleware.chain(endpoint.middlewares, endpoint_handler(entry), on_error: @on_error)
        Boto::Plugin::Stack.build(plugins, inner, on_error: @on_error, wrapper: @plugin_wrapper)
      end

      # The origin and the token come before the plugins, so they run even for a request no plugin would let through.
      def socket_handler(endpoint, plugins, entry)
        @entrance.wrap_handler(endpoint_stack(endpoint, plugins, entry))
      end

      def endpoint_handler(entry)
        lambda do |env|
          @runner.call(entry, env[PATH_PARAMS_KEY], env)
        rescue StandardError, NotImplementedError => e
          @on_error.call(ErrorBoundary.remember(env, e))
        end
      end
    end
  end
end
