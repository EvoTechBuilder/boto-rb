# frozen_string_literal: true

module Boto
  module Web
    # The live stream of one view. It takes the declarations of the endpoint the view mirrors (see Mirror), so its
    # :auth, authorize and middlewares run before the call; the call subscribes to the view's channels and the live
    # children's (see LiveRoutes) and answers the stream. Each message becomes an event named after the message, whose
    # data is the channel (and the paths to refresh): the publish data never reaches the browser.
    class EventsEndpoint < Boto::Endpoint
      NO_CHANNELS_MESSAGE = "this view has no channels for these params"
      # Set by Transports::Sse: the [path, channels] pairs of the children the browser sent.
      LIVE_CHILDREN_KEY = "boto.web.live_children"
      NO_SCHEMAS = {}.freeze

      class << self
        attr_accessor :view

        def name = view ? view.name : super

        # Declared events are the view's business: the stream forwards whatever the channels publish, by its frame.
        def events? = true

        def event_schemas = NO_SCHEMAS

        # A subclass per view, built at boot; the core compiles it and runs it through the builder, with no route.
        def for(view)
          klass = Class.new(self)
          klass.view = view
          Mirror.copy(klass, Mirror.source(view))
        end
      end

      # The channels come from the params alone: the mount of the view (its data) does not run when a stream opens.
      def call(**args)
        routes = LiveRoutes.build(self.class.view.instance_for(**args).channels,
                                  env.fetch(LIVE_CHILDREN_KEY, LiveRoutes::NO_CHILDREN))
        bad_request(NO_CHANNELS_MESSAGE) if routes.channels.empty?

        subscription = subscribe(*routes.channels)
        stream(subscription) { |events| events.forward(subscription, after: events.last_id, frame: routes.frame) }
      end
    end
  end
end
