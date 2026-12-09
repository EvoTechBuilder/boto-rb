# frozen_string_literal: true

require "json"

module Boto
  module Web
    module Transports
      # GET <base>/_boto/web/events?view=<snapshot>[&components=<JSON>]: the live updates of a view and of its live
      # children, the components param being the [{path, snapshot}] the browser sends. The request runs through the
      # view's events entry, so the App answers the stream with its limits, drain and Last-Event-ID. A view without a
      # live part (its own channels or a child's) has no entry, so it is refused before any stream.
      class Sse
        VIEW_PARAM = "view"
        COMPONENTS_PARAM = "components"
        QUERY_STRING = "QUERY_STRING"
        # Errors of the snapshot, answered in the protocol's shape. Others reach the App as usual.
        SNAPSHOT_ERRORS = [Snapshot::Error, Boto::Types::Invalid].freeze
        MISSING_VIEW = "the events request needs the view query param"
        MALFORMED_COMPONENTS = "the components param of the events request must be JSON"
        NO_CHANNELS = "this view has no channels, so it has no live updates"

        def initialize(builder:, views:, streams:, live_children:)
          @builder = builder
          @views = views
          @streams = streams
          @live_children = live_children
        end

        def call(env)
          view = @views.call(view_token(env))
          return refuse(Boto::Error::BadRequest.new(NO_CHANNELS)) unless @streams.key?(view.class)

          env[EventsEndpoint::LIVE_CHILDREN_KEY] = @live_children.call(view.class, components(env))
          @builder.run(@streams.fetch(view.class), Transports.path_params(view), env)
        rescue *SNAPSHOT_ERRORS => error
          refuse(error)
        end

        private

        def query(env) = Rack::Utils.parse_query(env.fetch(QUERY_STRING, ""))

        def view_token(env)
          token = query(env)[VIEW_PARAM]
          raise Snapshot::Invalid, MISSING_VIEW if token.nil? || token.empty?

          token
        end

        # The children are read as sent: ChildChannels checks each path and snapshot before any channel is used.
        def components(env)
          raw = query(env)[COMPONENTS_PARAM]
          raw.nil? ? [] : JSON.parse(raw)
        rescue JSON::ParserError
          raise Snapshot::Invalid, MALFORMED_COMPONENTS
        end

        def refuse(error) = Transports.json(*Failure.response(error)).to_a
      end
    end
  end
end
