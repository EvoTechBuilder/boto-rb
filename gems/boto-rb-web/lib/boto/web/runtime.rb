# frozen_string_literal: true

module Boto
  module Web
    # The objects one project shares across its views, built once at boot: the same registry, snapshot key and
    # renderer for every request. In development the snapshot key is generated per process (see Snapshot.build).
    class Runtime
      attr_reader :registry, :views, :renderer, :modules, :dispatcher

      def self.build(namespace:, env:, environment:, options:, clock: -> { Time.now })
        settings = Settings.new(**options)
        helpers = project_helpers(namespace)
        scope = ->(klass) { ScopedCss.attribute(klass) }
        registry = Registry.from_namespace(namespace)
        snapshot = Snapshot.build(env: env, environment: environment, ttl: settings.snapshot_ttl, clock: clock)
        renderer = Renderer.new(snapshot: snapshot, registry: registry, scope: scope, helpers: helpers.modules,
                                client_helper_names: helpers.client_helper_names)
        new(registry: registry, views: ViewLoader.new(snapshot: snapshot, registry: registry), renderer: renderer,
            modules: Modules.new(registry: registry, scope: scope, client_helpers: helpers.client_helpers),
            dispatcher: Dispatcher.new(snapshot: snapshot, renderer: renderer, registry: registry))
      end

      # The helper modules of Projeto::Helpers, when the project has them.
      def self.project_helpers(namespace)
        return ProjectHelpers.new([]) unless namespace.const_defined?(:Helpers, false)

        ProjectHelpers.from(namespace.const_get(:Helpers, false))
      end

      def initialize(registry:, views:, renderer:, modules:, dispatcher:)
        @registry = registry
        @views = views
        @renderer = renderer
        @modules = modules
        @dispatcher = dispatcher
        freeze
      end
    end
  end
end
