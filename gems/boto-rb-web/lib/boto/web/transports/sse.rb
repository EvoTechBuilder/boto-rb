# frozen_string_literal: true

module Boto
  module Web
    module Transports
      # GET <base>/_boto/web/events?view=<snapshot>: the live updates of a view. The snapshot names the view and its
      # signed params; the request runs through the view's events entry, so the App answers the stream with its limits,
      # drain and Last-Event-ID. A view without channels has no entry, so it is refused before any stream.
      class Sse
        VIEW_PARAM = "view"
        QUERY_STRING = "QUERY_STRING"
        # Errors of the snapshot, answered in the protocol's shape. Others reach the App as usual.
        SNAPSHOT_ERRORS = [Snapshot::Error, Boto::Types::Invalid].freeze
        MISSING_VIEW = "the events request needs the view query param"
        NO_CHANNELS = "this view has no channels, so it has no live updates"

        def initialize(builder:, views:, streams:)
          @builder = builder
          @views = views
          @streams = streams
        end

        def call(env)
          view = @views.call(view_token(env))
          return refuse(Boto::Error::BadRequest.new(NO_CHANNELS)) unless @streams.key?(view.class)

          @builder.run(@streams.fetch(view.class), Transports.path_params(view), env)
        rescue *SNAPSHOT_ERRORS => error
          refuse(error)
        end

        private

        def view_token(env)
          token = Rack::Utils.parse_query(env.fetch(QUERY_STRING, ""))[VIEW_PARAM]
          raise Snapshot::Invalid, MISSING_VIEW if token.nil? || token.empty?

          token
        end

        def refuse(error) = Transports.json(*Failure.response(error)).to_a
      end
    end
  end
end
