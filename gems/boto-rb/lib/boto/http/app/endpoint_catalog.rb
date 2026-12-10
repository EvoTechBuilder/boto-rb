# frozen_string_literal: true

module Boto
  class App
    # Boot only: finds the endpoints of a namespace, checks their declarations and registers each route
    # in the router, with its versions, plugins and :auth.
    class EndpointCatalog
      VIEW_VERBS = [Router::VERB_GET, "QUERY"].freeze
      VIEW_UNREGISTERED = "%<name>s is not an endpoint of this app, so it cannot have a view"
      VIEW_VERB = "%<name>s is %<verb>s: a view needs GET or QUERY"
      VIEW_RETURNS = "%<name>s needs returns to have a view"
      VIEW_EVENTS = "%<name>s declares events, so it cannot have a view"
      VIEW_TAKEN = "%<name>s already has a view"
      NAMED_AUTH_OPTIONS = "authenticate %<strategy>s uses a strategy of config/plugins.rb; its options go there"

      attr_reader :endpoints, :versions, :routes, :plugins_by_endpoint, :auth_by_endpoint, :versions_by_endpoint

      def initialize(namespace:, api_versions:, global_plugins:, endpoint_plugins:, env_name:, env:,
                     router:, entry_builder:)
        @global_plugins = global_plugins
        @endpoint_plugins = endpoint_plugins
        @env_name = env_name
        @env = env
        @router = router
        @entry_builder = entry_builder
        @namespace = namespace
        @auth_by_endpoint = {}
        @plugins_by_endpoint = {}
        @versions_by_endpoint = {}
        @routes = {}
        @entries = {}
        @owners = {}
        found = discover(namespace)
        @versions = build_versions(found, namespace, api_versions)
        @endpoints = found.each { |endpoint| register(endpoint, namespace) }.freeze
      end

      # An endpoint class an app extension adds: the same checks and plugins, but not listed in #endpoints.
      def register_extra(endpoint)
        register(endpoint, @namespace)
      end

      # The Entry of a registered endpoint class (nil for any other), used by in-process calls.
      def entry_for(endpoint)
        @entries[endpoint]
      end

      # Boot only: the entry of a registered GET or QUERY endpoint is rebuilt with the responder, and the router and the
      # index take the new one. The rebuilt handler closes over the new entry, so the view is seen at request time.
      def attach_view(endpoint, responder)
        entry = @entries[endpoint]
        check_viewable!(endpoint, entry)
        route = @routes.fetch(endpoint)
        replacement = @entry_builder.entry_for(endpoint, @plugins_by_endpoint.fetch(endpoint), route,
                                               @versions_by_endpoint[endpoint]&.deprecation_headers, view: responder)
        @router.replace(*route, replacement)
        @entries[endpoint] = replacement
      end

      # Called once the extensions have registered their endpoints: the index is read-only from then on.
      def seal
        @entries.freeze
      end

      # An endpoint an app extension runs with no route of its own: the same checks and plugins as a routed one, and
      # the route only names the entry (metrics, stream limits). The router does not know it.
      def unrouted_entry(endpoint, route)
        prepare!(endpoint)
        @entry_builder.entry_for(endpoint, endpoint_plugins_for(endpoint), route, nil)
      rescue ArgumentError => e
        raise BootError, "#{endpoint.name}: #{e.message}"
      end

      private

      def discover(namespace)
        found = []
        collect(namespace, "#{namespace.name}::", Set[namespace], found)
        found.sort_by(&:name)
      end

      def collect(mod, prefix, visited, found)
        mod.constants(false).each do |const_name|
          value = mod.const_get(const_name, false)
          next unless inside_namespace?(value, prefix) && visited.add?(value)

          found << value if endpoint?(value)
          collect(value, prefix, visited, found)
        end
      end

      def inside_namespace?(value, prefix)
        value.is_a?(Module) && value.name&.start_with?(prefix)
      end

      def endpoint?(value)
        value < Boto::Endpoint && !value.route.nil?
      end

      def check_viewable!(endpoint, entry)
        raise BootError, format(VIEW_UNREGISTERED, name: endpoint.name) unless entry

        verb = @routes.fetch(endpoint).first
        raise BootError, format(VIEW_VERB, name: endpoint.name, verb: verb) unless VIEW_VERBS.include?(verb)
        raise BootError, format(VIEW_EVENTS, name: endpoint.name) if entry.events
        raise BootError, format(VIEW_RETURNS, name: endpoint.name) unless entry.return_schema
        raise BootError, format(VIEW_TAKEN, name: endpoint.name) if entry.view
      end

      def prepare!(endpoint)
        check_path_params!(endpoint)
        endpoint.compile!
        check_skips!(endpoint)
      end

      def register(endpoint, namespace)
        prepare!(endpoint)
        version = @versions[ApiVersion.of(endpoint, namespace)]
        route = route_for_version(endpoint, version)
        claim_route!(endpoint, route)
        plugins = endpoint_plugins_for(endpoint)
        @versions_by_endpoint[endpoint] = version
        @routes[endpoint] = route
        @plugins_by_endpoint[endpoint] = plugins
        @auth_by_endpoint[endpoint] = plugins.find { |plugin| plugin.class.plugin_name == AUTH_PLUGIN }
        entry = @entry_builder.entry_for(endpoint, plugins, route, version&.deprecation_headers)
        @router.add(*route, entry)
        @entries[endpoint] = entry
        entry
      rescue Router::DuplicateRouteError, ArgumentError => e
        raise BootError, "#{endpoint.name}: #{e.message}"
      end

      # One route, one endpoint: the message names both classes and the files that declare them.
      def claim_route!(endpoint, route)
        key = route.join(" ")
        owner = @owners[key]
        raise BootError, "#{describe(endpoint)}: route #{key} is already declared by #{describe(owner)}" if owner

        @owners[key] = endpoint
      end

      def describe(endpoint)
        file = Object.const_source_location(endpoint.name)&.first
        "#{endpoint.name} (#{file || "unknown file"})"
      end

      # The folder already names the version, so a declared route that repeats it would be served twice.
      def route_for_version(endpoint, version)
        return endpoint.route unless version

        verb, path = endpoint.route
        prefix = "/#{version.name}"
        check_no_prefix!(path, prefix)
        [verb, path == ROOT_PATH ? prefix : "#{prefix}#{path}"].freeze
      end

      def check_no_prefix!(path, prefix)
        return unless path == prefix || path.start_with?("#{prefix}/")

        rest = path.delete_prefix(prefix)
        rest = ROOT_PATH if rest.empty?
        raise ArgumentError, format(VERSION_PREFIX_MESSAGE, path: path, prefix: prefix, rest: rest)
      end

      # Versions come from the endpoint folders; a declared version without any endpoint is a typo or a leftover.
      def build_versions(endpoints, namespace, declared)
        versions = endpoints.filter_map { |endpoint| ApiVersion.of(endpoint, namespace) }.uniq.map do |name|
          ApiVersion.build(name, **declared.fetch(name, EMPTY))
        end
        versions.sort_by!(&:number)
        check_declared!(declared, versions)
        versions.to_h { |version| [version.name, version] }.freeze
      end

      def check_declared!(declared, versions)
        missing = declared.keys - versions.map(&:name)
        return if missing.empty?

        found = versions.empty? ? NO_VERSION_NAMES : versions.map(&:name).join(VERSION_LIST_SEPARATOR)
        raise BootError, format(VERSION_MISSING_MESSAGE, name: missing.first, found: found)
      end

      def check_path_params!(endpoint)
        missing = endpoint.path_param_names - endpoint.params.names
        return if missing.empty?

        raise BootError, "#{endpoint.name}: path param :#{missing.first} is not declared"
      end

      def check_skips!(endpoint)
        endpoint.skipped_plugins.each { |name| check_skip!(endpoint, name) }
      end

      def check_skip!(endpoint, name)
        raise BootError, "#{endpoint.name}: cannot skip global plugin :#{name}" if plugin_named?(@global_plugins, name)
        return if plugin_named?(@endpoint_plugins, name)

        raise BootError, "#{endpoint.name}: skip :#{name} but plugin :#{name} is not enabled"
      end

      def plugin_named?(plugins, name)
        plugins.any? { |plugin| plugin.class.plugin_name == name }
      end

      def endpoint_plugins_for(endpoint)
        plugins = @endpoint_plugins.reject { |plugin| endpoint.skipped_plugins.include?(plugin.class.plugin_name) }
        return plugins unless endpoint.authentication

        with_endpoint_auth(plugins, endpoint_auth(endpoint))
      end

      # The endpoint's :auth takes the project's :auth slot; with no project :auth (or it is skipped), the first slot.
      def with_endpoint_auth(plugins, auth)
        index = plugins.index { |plugin| plugin.class.plugin_name == AUTH_PLUGIN } || 0
        plugins.reject { |plugin| plugin.class.plugin_name == AUTH_PLUGIN }.insert(index, auth)
      end

      def endpoint_auth(endpoint)
        strategy, options = endpoint.authentication
        return named_auth(strategy, options) if named_strategy?(strategy)

        Configuration.new(env_name: @env_name, env: @env)
                     .declare_plugin(AUTH_PLUGIN, strategy: strategy, **options)
                     .plugin(AUTH_PLUGIN)
      end

      # A named strategy is declared once in config/plugins.rb, so the endpoint borrows it and cannot set options.
      def named_auth(strategy, options)
        raise ArgumentError, format(NAMED_AUTH_OPTIONS, strategy: strategy.inspect) unless options.empty?

        project_auth.for_strategy(strategy)
      end

      def named_strategy?(strategy)
        auth = project_auth
        auth.respond_to?(:named_strategy?) && auth.named_strategy?(strategy)
      end

      def project_auth
        @endpoint_plugins.find { |plugin| plugin.class.plugin_name == AUTH_PLUGIN }
      end
    end
  end
end
