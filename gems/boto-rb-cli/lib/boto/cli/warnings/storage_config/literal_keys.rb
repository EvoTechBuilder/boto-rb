# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      module StorageConfig
        # An access key written in config/storage.yml is committed with the file. A value from ERB has "<%" on its
        # line and is left alone. Only warns.
        class LiteralKeys
          KEY_LINE = /\A[ \t]*(access_key_id|secret_access_key):[ \t]*[^\s#]/
          ERB_OPEN = "<%"
          MESSAGE = "%<path>s:%<line>d: %<key>s is written in the file; read it from credentials instead"

          def initialize(services:)
            @services = services
          end

          def warnings
            @services.text.each_line.with_index(1).filter_map { |line, number| message(line, number) }
          end

          private

          def message(line, number)
            match = KEY_LINE.match(line)
            return if match.nil? || line.include?(ERB_OPEN)

            format(MESSAGE, path: @services.path, line: number, key: match[1])
          end
        end
      end
    end
  end
end
