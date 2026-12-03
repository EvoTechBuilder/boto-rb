# frozen_string_literal: true

module Boto
  module Migration
    module Recorders
      # The `t` inside create_table while the migration is only recorded: each call gets the checks TableWriter applies.
      class TableRecorder
        Database::TypeCatalog::SQL.each_key do |type|
          define_method(type) { |name, **options| column(type, name, **options) }
        end

        def initialize(recorder, table)
          @recorder = recorder
          @table = table
        end

        def column(type, name, **options)
          @recorder.guard do
            Database::TypeCatalog.check!(type, options)
            add_column(name)
          end
        end

        def native(name, _sql)
          @recorder.guard { add_column(name) }
        end

        def references(name, **options)
          @recorder.reference(@table, name, **options)
        end

        def primary_key(columns)
          @recorder.guard { @recorder.check_composite_key(@table, columns) }
        end

        def index(columns, unique: false)
          @recorder.guard { @recorder.check_columns(@table, columns) }
        end

        # t.strin :name is the commonest typo: it becomes an unknown type problem with a suggestion,
        # not a NoMethodError.
        def method_missing(type, name = nil, **options)
          return super unless name.is_a?(Symbol) || name.is_a?(String)

          column(type, name, **options)
        end

        def respond_to_missing?(*) = false

        private

        def add_column(name)
          Dsl::Identifier.check!(name).tap { @recorder.tables.add_column(@table, _1) }
        end
      end
    end
  end
end
