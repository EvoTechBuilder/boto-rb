# frozen_string_literal: true

require "json"

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # The params of a job: JSON values, with Hashes and lists nested up to a depth, a count per level, a length
        # per text and a total size. The agent cuts them already; the panel checks them again.
        module JobParams
          MAX_ENTRIES = 20
          MAX_TEXT = 200
          MAX_KEY = 64
          MAX_DEPTH = 3
          MAX_BYTES = 4096

          def self.call(value)
            raise Invalid, "params must be an object" unless value.is_a?(Hash)

            data = hash_of(value, 1)
            raise Invalid, "params are larger than #{MAX_BYTES} bytes" if JSON.generate(data).bytesize > MAX_BYTES

            data
          end

          def self.hash_of(value, depth)
            check_depth(depth)
            raise Invalid, "params object must be an object" unless value.is_a?(Hash)
            raise Invalid, "params object has more than #{MAX_ENTRIES} entries" if value.size > MAX_ENTRIES

            value.to_h { |key, item| [key_of(key), item_of(item, depth)] }
          end

          def self.list_of(value, depth)
            check_depth(depth)
            raise Invalid, "params list has more than #{MAX_ENTRIES} items" if value.size > MAX_ENTRIES

            value.map { |item| item_of(item, depth) }
          end

          def self.item_of(value, depth)
            case value
            when nil, true, false, Integer then value
            when Float then finite_float(value)
            when String then text_of(value)
            when Hash then hash_of(value, depth + 1)
            when Array then list_of(value, depth + 1)
            else raise Invalid, "params values must be JSON values"
            end
          end

          def self.check_depth(depth)
            raise Invalid, "params nest deeper than #{MAX_DEPTH} levels" if depth > MAX_DEPTH
          end

          def self.key_of(key)
            valid = key.is_a?(String) && key.length.between?(1, MAX_KEY)
            raise Invalid, "params keys must be text of up to #{MAX_KEY} characters" unless valid

            key
          end

          def self.finite_float(value)
            raise Invalid, "params numbers must be finite" unless value.finite?

            value
          end

          def self.text_of(value)
            raise Invalid, "params texts must be up to #{MAX_TEXT} characters" if value.length > MAX_TEXT

            value
          end
        end
      end
    end
  end
end
