# frozen_string_literal: true

require "json"

module Boto
  module ManagementUi
    # The panel's retry and delete requests: POST /monitor/services/<service>/jobs/<job_id>/<retry|delete>. The order is
    # fixed and the store is touched last: method, route shape, the guard (Guard), then the service's state.
    class JobRequest
      METHOD = "POST"
      JSON_TYPE = "application/json"
      NO_STORE = "no-store"

      # store: a lambda that opens the store on use, so a request that is refused never opens the database.
      def initialize(store:, guard:, clock: Time)
        @store = store
        @guard = guard
        @clock = clock
      end

      # Returns nil for a path that is not a job request, so the caller goes on to the other apps.
      def call(env, user:)
        route = Route.match(env["PATH_INFO"].to_s)
        return nil unless route
        return error(405, "method not allowed", "allow" => METHOD) unless env["REQUEST_METHOD"] == METHOD
        return error(404, "not found") unless route.valid?

        refusal = @guard.refusal(env)
        return error(403, refusal) if refusal

        accept(route, user)
      end

      private

      def accept(route, user)
        store = @store.call
        return error(404, "not found") unless store.jobs?(route.service)
        return error(403, "panel actions are off for this service") unless store.panel_actions?(route.service)
        return error(429, "too many open requests") if too_many?(store, route.service)

        action = store.request_job_action(route.service, route.id, route.action,
                                          user[0, Monitor::JobActions::MAX_USER], now: @clock.now)
        json(202, action.slice("action", "status"))
      end

      def too_many?(store, service)
        store.open_job_actions(service, now: @clock.now) >= Monitor::JobActions::MAX_OPEN
      end

      def error(status, message, headers = {})
        json(status, { "error" => message }, headers)
      end

      def json(status, body, headers = {})
        text = JSON.generate(body)
        head = { "content-type" => JSON_TYPE, "cache-control" => NO_STORE, "content-length" => text.bytesize.to_s }
        [status, head.merge(headers), [text]]
      end
    end
  end
end
