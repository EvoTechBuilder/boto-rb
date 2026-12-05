# frozen_string_literal: true

module Boto
  module Web
    # Called by the core at each boot of a project (Boto::AppExtensions): each view becomes a GET route, the action
    # route POST <base>/_boto/web and the assets under /boto-web/. Stateless, so one instance serves every project.
    class AppExtension
      ACTIONS_PATH = "/_boto/web"
      EVENTS_PATH = "/_boto/web/events"
      # The label of the events entries: they share one route, the router never matches them.
      EVENTS_ROUTE = ["GET", EVENTS_PATH].freeze
      # The runtime has a folder per concern (runtime/, dom/, net/, template/ruby/): one route per depth.
      ASSETS_PATHS = %w[/boto-web/:file /boto-web/:folder/:file /boto-web/:folder/:subfolder/:file].freeze
      COMPONENTS_PATH = "/boto-web/components/:name"

      def call(builder)
        runtime = Runtime.build(namespace: builder.namespace, env: builder.env, environment: builder.env_name,
                                options: builder.options.fetch(:web, {}))
        pages = runtime.registry.views.to_h { |view| [view, builder.endpoint(PageEndpoint.for(view, runtime))] }
        install_actions(builder, runtime, pages)
        install_events(builder, runtime)
        install_assets(builder, runtime.modules)
      end

      private

      def install_actions(builder, runtime, pages)
        transport = Transports::Http.new(builder: builder, views: runtime.views, pages: pages)
        builder.raw("POST", ACTIONS_PATH, transport.method(:call))
      end

      # Only the views that subscribe get an entry: the others have no live updates to stream.
      def install_events(builder, runtime)
        streams = runtime.registry.views.select { |view| view.definition.channels_block }.to_h do |view|
          [view, builder.unrouted_entry(EventsEndpoint.for(view), EVENTS_ROUTE)]
        end
        transport = Transports::Sse.new(builder: builder, views: runtime.views, streams: streams)
        builder.raw("GET", EVENTS_PATH, transport.method(:call))
      end

      def install_assets(builder, modules)
        assets = Assets.new(modules: modules)
        ASSETS_PATHS.each { |path| builder.raw("GET", path, assets.method(:file)) }
        builder.raw("GET", COMPONENTS_PATH, assets.method(:component))
      end
    end
  end
end
