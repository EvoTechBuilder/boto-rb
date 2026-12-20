# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # A config reads keys that production does not set, so they were checked with the development .env values.
      # Only warns: the check still passes.
      class EnvFallback
        MESSAGE = "%<path>s reads %<keys>s, which production does not set here; " \
                  "checked with the values of development's .env files."

        def initialize(path:, keys:)
          @path = path
          @keys = keys
        end

        def warnings
          return [] if @keys.empty?

          [format(MESSAGE, path: @path, keys: @keys.join(", "))]
        end
      end
    end
  end
end
