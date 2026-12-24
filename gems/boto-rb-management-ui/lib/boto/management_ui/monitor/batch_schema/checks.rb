# frozen_string_literal: true

require "time"

module Boto
  module ManagementUi
    module Monitor
      module BatchSchema
        # Primitive checks shared by the batch validators. Each one returns the value or raises Invalid.
        module Checks
          module_function

          def stringify(value, name)
            raise Invalid, "#{name} must be an object" unless value.is_a?(Hash)

            value.transform_keys(&:to_s)
          end

          def count(value, name)
            raise Invalid, "#{name} must be an Integer >= 0" unless value.is_a?(Integer) && value >= 0

            value
          end

          # JSON reads 1e999 as Infinity, which passes a plain >= 0 test.
          def number(value, name)
            raise Invalid, "#{name} must be a number >= 0" unless value.is_a?(Numeric) && value.finite? && value >= 0

            value
          end

          def text(value, name, max:)
            valid = value.is_a?(String) && value.length.between?(1, max)
            raise Invalid, "#{name} must be a String of 1 to #{max} characters" unless valid

            value
          end

          def optional_text(value, name, max:)
            value.nil? ? nil : text(value, name, max: max)
          end

          def hex(value, name, length:)
            valid = value.is_a?(String) && value.match?(/\A\h{#{length}}\z/)
            raise Invalid, "#{name} must be #{length} hexadecimal characters" unless valid

            value
          end

          def optional_hex(value, name, length:)
            value.nil? ? nil : hex(value, name, length: length)
          end

          def status(value, name)
            valid = value.nil? || (value.is_a?(Integer) && STATUS_RANGE.cover?(value))
            raise Invalid, "#{name} must be an HTTP status from 100 to 599 or null" unless valid

            value
          end

          def one_of(value, name, options)
            raise Invalid, "#{name} must be one of #{options.join(', ')}" unless options.include?(value)

            value
          end

          # Lists come with a cap, so one batch cannot make the store grow without limit.
          def list(value, name, max: nil)
            raise Invalid, "#{name} must be a list" unless value.is_a?(Array)
            raise Invalid, "#{name} has more than #{max} items" if max && value.size > max

            value
          end

          def timestamp(value, name)
            Time.iso8601(value)
            value
          rescue ArgumentError, TypeError
            raise Invalid, "#{name} must be an ISO 8601 time"
          end

          def optional_type(value, name, type)
            raise Invalid, "#{name} must be a #{type} or null" unless value.nil? || value.is_a?(type)

            value
          end

          def optional_timestamp(value, name)
            value.nil? ? nil : timestamp(value, name)
          end

          def boolean(value, name)
            raise Invalid, "#{name} must be true or false" unless [true, false].include?(value)

            value
          end
        end
      end
    end
  end
end
