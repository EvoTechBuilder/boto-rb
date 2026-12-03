# frozen_string_literal: true

require "json"

module Boto
  class Repository
    module Mapping
      # Turns what a driver returns into the Ruby type of a model field. Each converter leaves other values alone,
      # so a value that already has the right type (or is nil) passes through unchanged.
      module TypeConversion
        BY_TYPE = {
          BigDecimal => ->(value) { value.is_a?(String) ? BigDecimal(value) : value },
          Float => ->(value) { value.is_a?(String) ? Float(value) : value },
          Date => ->(value) { value.is_a?(String) ? Sequel.string_to_date(value) : value },
          Time => ->(value) { value.is_a?(String) ? Sequel.string_to_datetime(value) : value },
          Boto::Json => ->(value) { value.is_a?(String) ? JSON.parse(value) : value },
          Boto::Boolean => ->(value) { value.is_a?(Integer) ? !value.zero? : value }
        }.freeze

        module_function

        # nil for a type that comes back as it goes in (String, Integer, Boto::Uuid), so the mapper skips it.
        def for(type) = BY_TYPE[type]
      end
    end
  end
end
