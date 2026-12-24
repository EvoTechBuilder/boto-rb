# frozen_string_literal: true

module Boto
  module ManagementUi
    class JobRequest
      # A path of the shape /monitor/services/<service>/jobs/<job_id>/<action>. The shape alone is the route: a value
      # that is not valid is answered 404 by JobRequest, before anything else.
      class Route
        PATH = %r{\A/monitor/services/(?<service>[^/]+)/jobs/(?<job_id>[^/]+)/(?<action>[^/]+)\z}
        SERVICE = /\A#{Monitor::Api::SERVICE}\z/
        JOB_ID = /\A[1-9]\d{0,18}\z/
        MAX_JOB_ID = 9_223_372_036_854_775_807

        attr_reader :service, :action

        def self.match(path)
          found = PATH.match(path)
          return unless found

          new(**found.named_captures.to_h { |key, value| [key.to_sym, Monitor::Text.utf8(value)] })
        end

        def initialize(service:, job_id:, action:)
          @service = service
          @job_id = job_id
          @action = action
        end

        def valid?
          SERVICE.match?(@service) && JOB_ID.match?(@job_id) && id <= MAX_JOB_ID &&
            Monitor::JobActions::ACTIONS.include?(@action)
        end

        def id = @job_id.to_i
      end
    end
  end
end
