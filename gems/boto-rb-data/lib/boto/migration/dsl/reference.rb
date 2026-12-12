# frozen_string_literal: true

module Boto
  module Migration
    module Dsl
      # references :category adds category_id, typed like the primary key of the table it points at.
      class Reference
        ON_DELETE = %i[restrict cascade set_null].freeze
        PRIMARY_KEY = :id

        attr_reader :column, :table, :null, :type

        def initialize(name, to: nil, type: nil, on_delete: nil, null: false)
          check_on_delete!(on_delete)
          Database::TypeCatalog.check!(type, {}) if type
          @column = Identifier.check!("#{name}_id")
          @table = Identifier.check!(to || plural(name))
          @type = type
          @on_delete = on_delete
          @null = null
        end

        def foreign_key_options(pool)
          { type: foreign_key_type(pool), null: null, on_delete: @on_delete }.compact
        end

        private

        # An explicit type: is the Boto type of the foreign key; the target's primary key is checked by the plan.
        def foreign_key_type(pool)
          return Database::TypeCatalog.sql_type(@type, pool.ddl.database_type) if @type

          primary_key_type(pool)
        end

        # A foreign key points at the id, so a table without one (id: false) cannot be referenced.
        def primary_key_type(pool)
          id = pool.schema.columns(table).find { _1.name == PRIMARY_KEY }
          raise ArgumentError, "table #{table.inspect} has no id to reference" unless id

          id.db_type
        end

        def plural(name)
          name = name.to_s
          name.end_with?("y") ? "#{name.delete_suffix("y")}ies" : "#{name}s"
        end

        def check_on_delete!(action)
          return if action.nil? || ON_DELETE.include?(action)

          raise ArgumentError, "on_delete must be one of #{ON_DELETE.join(", ")}"
        end
      end
    end
  end
end
