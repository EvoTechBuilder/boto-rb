# frozen_string_literal: true

module Boto
  module Web
    module Transports
      # POST <base>/_boto/web: reads the envelope, finds the view of its snapshot and runs the request through the
      # pipeline of that view (its :auth, :csrf, authorize, rate_limit and middlewares), with the signed params as the
      # path params. The entry of the view (its page, or its action route for an endpoint view) runs the action or the
      # refresh.
      class Http
        # Errors of the envelope and the snapshot: answered in the protocol's shape. Others reach the App as usual.
        ENVELOPE_ERRORS = [Protocol::BadRequest, Snapshot::Error, Boto::Types::Invalid].freeze

        def initialize(builder:, views:, entries:)
          @builder = builder
          @views = views
          @entries = entries
        end

        def call(env)
          envelope, view = read_target(env)
          env[PageRoute::ENVELOPE_KEY] = envelope
          @builder.run(@entries.fetch(view.class), Transports.path_params(view), env)
        rescue *ENVELOPE_ERRORS => error
          Transports.json(*Failure.response(error)).to_a
        end

        private

        def read_target(env)
          envelope = Protocol.parse(Boto::RequestBody.read(env))
          [envelope, @views.call(envelope["view"])]
        end
      end
    end
  end
end
