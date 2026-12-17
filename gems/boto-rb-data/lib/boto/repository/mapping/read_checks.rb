# frozen_string_literal: true

module Boto
  class Repository
    module Mapping
      # Decides, at prepare!, which fields of a model a read can skip. A field is trusted only when the database
      # guarantees every rule the model puts on it; a rule the database does not guarantee sends the field through
      # Check.value on each row.
      module ReadChecks
        VARCHAR = /\A(?:varchar|character varying)\((\d+)\)\z/
        NUMERIC = /\A(?:numeric|decimal)\((\d+),\s*(\d+)\)\z/

        module_function

        # The names of the fields whose every rule the database guarantees, frozen. A field without a column is not
        # trusted: the boot reports the missing column before any read.
        def trusted(model, columns, enforces)
          model.field_definitions.filter_map do |definition|
            column = columns[definition.name]
            definition.name if column && guaranteed?(definition, column, enforces)
          end.freeze
        end

        def guaranteed?(definition, column, enforces)
          required_guaranteed?(definition, column, enforces) &&
            type_guaranteed?(enforces) &&
            max_guaranteed?(definition, column, enforces) &&
            precision_guaranteed?(definition, column, enforces) &&
            other_constraints?(definition)
        end

        # Only a required field depends on NOT NULL; an optional one accepts nil in any column.
        def required_guaranteed?(definition, column, enforces)
          !definition.required || (enforces.include?(:not_null) && !column.null)
        end

        def type_guaranteed?(enforces) = enforces.include?(:type)

        # Only a String's max: is a column length; with any other type it is a rule the database does not know.
        def max_guaranteed?(definition, column, enforces)
          max = definition.constraints[:max]
          return true if max.nil?
          return false unless definition.type == String && enforces.include?(:varchar_length)

          varchar_within?(column, max)
        end

        def varchar_within?(column, max)
          match = VARCHAR.match(column.db_type)
          !match.nil? && match[1].to_i <= max
        end

        def precision_guaranteed?(definition, column, enforces)
          return true if definition.precision.nil? && definition.scale.nil?

          enforces.include?(:numeric_precision) && numeric_matches?(definition, column)
        end

        def numeric_matches?(definition, column)
          match = NUMERIC.match(column.db_type)
          !match.nil? && match[1].to_i == definition.precision && match[2].to_i == definition.scale
        end

        # Every constraint besides max: (in:, min:, format:...) is checked on read, the database has no such rule.
        def other_constraints?(definition)
          definition.constraints.except(:max).empty?
        end
      end
    end
  end
end
