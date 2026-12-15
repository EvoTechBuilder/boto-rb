# frozen_string_literal: true

module Boto
  class Repository
    module Mapping
      # The table column types each model type may map to. A text column can hold a String field, and a bigint
      # column an Integer one.
      module ColumnTypes
        CATALOG = {
          String => %i[string text],
          Integer => %i[integer bigint],
          Float => %i[float],
          BigDecimal => %i[decimal],
          Boto::Boolean => %i[boolean],
          Date => %i[date],
          Time => %i[time],
          Boto::LocalTime => %i[time],
          Boto::Json => %i[json],
          Boto::Attachment => %i[json],
          Boto::Uuid => %i[uuid]
        }.freeze

        module_function

        def compatible?(type, column)
          CATALOG.fetch(type, []).any? { Boto::Database::TypeCatalog.compatible?(it, column) }
        end

        def expected(type) = CATALOG.fetch(type, []).join(" or ")
      end
    end
  end
end
