# frozen_string_literal: true

require "socket"

module Boto
  module Telemetry
    # Identifies one process of the service. Each forked worker exports its own series under its id,
    # so the backend sums the instances instead of one worker overwriting the others.
    module Instance
      ID_KEY = "service.instance.id"

      module_function

      def resource
        OpenTelemetry::SDK::Resources::Resource.create(ID_KEY => id)
      end

      def id(pid: Process.pid, hostname: Socket.gethostname) = "#{hostname}-#{pid}"
    end
  end
end
