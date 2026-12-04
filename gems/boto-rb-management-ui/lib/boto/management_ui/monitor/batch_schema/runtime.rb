# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # The runtime of the process that sent the batch. Every field is optional, and null is allowed.
        module Runtime
          extend Checks

          def self.call(value)
            stringify(value, "runtime").slice(*RUNTIME_KEYS, "memory_source", "pool")
                                       .to_h { |key, item| [key, field(key, item)] }
          end

          def self.field(key, item)
            case key
            when "memory_source" then optional_text(item, key, max: MAX_MEMORY_SOURCE_LENGTH)
            when "pool" then pool(item)
            else optional_type(item, key, Numeric)
            end
          end

          def self.pool(value)
            return nil if value.nil?

            stringify(value, "pool").slice(*POOL_KEYS).to_h { |key, item| [key, optional_type(item, key, Numeric)] }
          end
        end
      end
    end
  end
end
