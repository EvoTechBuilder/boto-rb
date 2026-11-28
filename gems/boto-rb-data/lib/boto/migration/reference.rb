# frozen_string_literal: true

module Boto
  module Migration
    # references :category adds category_id, typed like the primary key of the table it points at.
    class Reference
      ON_DELETE = %i[restrict cascade set_null].freeze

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

      def foreign_key_options(db)
        { type: foreign_key_type(db), null: null, on_delete: @on_delete }.compact
      end

      private

      # An explicit type: is the Boto type of the foreign key; the target's primary key is checked by the plan.
      def foreign_key_type(db)
        return Database::TypeCatalog.sql_type(@type, db.database_type) if @type

        primary_key_type(db)
      end

      def primary_key_type(db)
        primary = db.schema(table, reload: true).find { |_name, info| info[:primary_key] }
        raise ArgumentError, "#{table} has no primary key to reference" unless primary

        primary.last[:db_type]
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
