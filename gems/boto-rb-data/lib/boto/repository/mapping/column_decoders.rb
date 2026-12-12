# frozen_string_literal: true

module Boto
  class Repository
    module Mapping
      # One decoder per selected member, read at boot from the table's columns. The logical type comes from the
      # database, so Data entities (which declare no types) decode the same way as models.
      module ColumnDecoders
        module_function

        def for(members, columns, dialect_name)
          by_name = columns.to_h { [_1.name, _1] }
          members.map { decoder(by_name[_1], dialect_name) }.freeze
        end

        def decoder(column, dialect_name)
          return unless column && Boto::Orm::Decoder::TYPES.include?(column.type)

          Boto::Orm::Decoder.for(column.type, dialect_name)
        end
      end
    end
  end
end
