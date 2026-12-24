# frozen_string_literal: true

module Boto
  module ManagementUi
    class JobRequest
      # The host and port a browser sends in Origin and Host, lowercased. A value that does not parse is nil.
      module Authority
        ORIGIN = %r{\Ahttps?://(?<authority>[^/?#@\s]+)\z}i
        HOST = /\A(?<name>\[[0-9a-f:.]+\]|[a-z0-9-]+(?:\.[a-z0-9-]+)*)(?::(?<port>\d{1,5}))?\z/i
        Parsed = Data.define(:name, :port)

        module_function

        def of_host(value)
          found = HOST.match(value.to_s)
          found && Parsed.new(name: found[:name].downcase, port: found[:port])
        end

        def of_origin(value)
          found = ORIGIN.match(value.to_s)
          found && of_host(found[:authority])
        end
      end
    end
  end
end
