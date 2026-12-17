# frozen_string_literal: true

require "date"
require "json"
require "time"

module Boto
  class Repository
    module Mapping
      # Turns what a driver returns into the Ruby type of a model field. A column can hold the field's value in
      # another form (text for a decimal, 0 and 1 for a boolean), so the model converts it by its own type. Each
      # converter leaves other values alone, so a value that already has the right type (or is nil) passes through.
      module TypeConversion
        BY_TYPE = {
          BigDecimal => ->(value) { value.is_a?(String) ? BigDecimal(value) : value },
          Float => ->(value) { value.is_a?(String) ? Float(value) : value },
          Date => ->(value) { value.is_a?(String) ? Date.parse(value) : value },
          Time => ->(value) { value.is_a?(String) ? Time.parse(value) : value },
          Boto::Json => ->(value) { value.is_a?(String) ? JSON.parse(value) : value },
          Boto::Boolean => ->(value) { value.is_a?(Integer) ? !value.zero? : value },
          Boto::Attachment => ->(value) { attachment(value) }
        }.freeze

        # A field that is checked gets its LocalTime stored by Check.value; one that is not checked stores it here,
        # since restore takes the value as it is.
        UNCHECKED_BY_TYPE = BY_TYPE.merge(
          Boto::LocalTime => ->(value) { Boto::Model::Check.stored(Boto::LocalTime, value) }
        ).freeze

        module_function

        # nil for a type that comes back as it goes in (String, Integer, Boto::Uuid), so the mapper skips it.
        def for(type, checked: true) = (checked ? BY_TYPE : UNCHECKED_BY_TYPE)[type]

        # SQLite returns the JSON text, PostgreSQL (jsonb) the decoded Hash; both become the Attachment.
        def attachment(value)
          case value
          when String then Boto::Attachment.from_h(JSON.parse(value))
          when Hash then Boto::Attachment.from_h(value)
          else value
          end
        end
      end
    end
  end
end
