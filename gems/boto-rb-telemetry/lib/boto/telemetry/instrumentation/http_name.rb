# frozen_string_literal: true

module Boto
  module Telemetry
    module Instrumentation
      # Names an outgoing HTTP call as "GET host:port/path status". The query and the userinfo of the authority stay
      # out of the name, and numeric or UUID segments become ":id", so one route groups all its calls.
      module HttpName
        ID_SEGMENT = /\A(\d+|\h{8}-\h{4}-\h{4}-\h{4}-\h{12})\z/
        ID = ":id"
        SEPARATOR = "/"
        QUERY_START = "?"
        USERINFO_END = "@"
        PORT_START = ":"

        module_function

        def call(verb:, authority:, path:, status: nil)
          [verb, host_port(authority) + route(path), status].compact.join(" ")
        end

        # The host alone, without userinfo or port: what the propagate: list is compared with.
        def host(authority)
          host_port(authority).split(PORT_START).first
        end

        def host_port(authority)
          authority.rpartition(USERINFO_END).last
        end

        def route(path)
          path_only = path.to_s.split(QUERY_START, 2).first.to_s
          path_only.split(SEPARATOR, -1).map { |segment| id_segment?(segment) ? ID : segment }.join(SEPARATOR)
        end

        def id_segment?(segment)
          ID_SEGMENT.match?(segment)
        end
      end
    end
  end
end
