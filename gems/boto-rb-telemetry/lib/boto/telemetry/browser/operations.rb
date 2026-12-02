# frozen_string_literal: true

require "json"
require "set"

module Boto
  module Telemetry
    module Browser
      # The "ref.operation" names the client knows, written by the build of the spa. Read once at boot; a missing file
      # means none, so every call the browser reports is dropped.
      module Operations
        MESSAGE = "telemetry: dist/.boto/operations.json must be a JSON Array of \"ref.operation\" Strings"

        module_function

        def read(path)
          return Set.new unless path && File.file?(path)

          list = JSON.parse(File.read(path))
          raise ArgumentError, MESSAGE unless list.is_a?(Array) && list.all?(String)

          Set.new(list)
        rescue JSON::ParserError
          raise ArgumentError, MESSAGE
        end
      end
    end
  end
end
