# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      # One column as the DDL needs it. NO_DEFAULT means the column gets no DEFAULT clause.
      class ColumnDef < Data.define(:name, :sql_type, :primary_key, :null, :default, :unique, :index, :identity)
        NO_DEFAULT = Object.new.freeze
        OPTIONS = { primary_key: false, null: true, default: NO_DEFAULT, unique: false, index: false,
                    identity: false }.freeze

        def self.build(name, sql_type, **options)
          new(name: name.to_sym, sql_type: sql_type, **OPTIONS, **options)
        end
      end
    end
  end
end
