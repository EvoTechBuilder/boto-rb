# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # The variables a run adds to the env of every project: the gateway shows the management ui's link from them.
      module CompanionEnv
        MANAGEMENT = :management_ui
        MANAGEMENT_URL = "BOTO_MANAGEMENT_URL"
        URL_FORMAT = "http://%<host>s:%<port>d"

        module_function

        # ports: name => port of the companions; host: the address the run announces, as the other URLs do.
        def variables(ports, host)
          port = ports[MANAGEMENT]
          return {} unless port

          { MANAGEMENT_URL => format(URL_FORMAT, host: host, port: port) }
        end
      end
    end
  end
end
