# frozen_string_literal: true

module Boto
  module Web
    # The live stream of one view. It takes the view's declarations (as PageEndpoint does), so its :auth, authorize
    # and middlewares run before the call; the call subscribes to the view's channels and answers the stream. Each
    # message becomes an event named after the message, whose data is the channel only: the publish data never reaches
    # the browser, which refreshes the view instead.
    class EventsEndpoint < Boto::Endpoint
      NO_CHANNELS_MESSAGE = "this view has no channels for these params"
      NO_SCHEMAS = {}.freeze
      CHANNEL_FRAME = ->(message) { { channel: message.channel } }.freeze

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
          PageEndpoint::DECLARATIONS.each { |ivar| klass.instance_variable_set(ivar, view.instance_variable_get(ivar)) }
          klass
        end
      end

      # The channels come from the params alone: the mount of the view (its data) does not run when a stream opens.
      def call(**args)
        channels = self.class.view.instance_for(**args).channels
        bad_request(NO_CHANNELS_MESSAGE) if channels.empty?

        subscription = subscribe(*channels)
        stream(subscription) { |events| events.forward(subscription, after: events.last_id, frame: CHANNEL_FRAME) }
      end
    end
  end
end
