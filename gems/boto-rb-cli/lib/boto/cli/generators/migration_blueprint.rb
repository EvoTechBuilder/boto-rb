# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Turns `boto generate migration <project> <name>` into a timestamped file in db/migrations.
      # Migrations have no test.
      # With a table, the file creates it with the given columns, as `boto generate model` does.
      # The table comes from `create_<table>` or --table; the columns come from MigrationColumns.
      class MigrationBlueprint
        KIND = "migration"
        LAYOUT_KIND = :migrations
        SOURCE_TEMPLATE = "file.rb.erb"
        TABLE_TEMPLATE = "create_table.rb.erb"
        # Plain snake_case only: a "/" would put the timestamp in a folder name.
        NAME_PATTERN = /\A[a-z][a-z0-9_]*\z/
        NAME_MESSAGE = %(invalid migration name "%s" (use lowercase snake_case, e.g. create_products))
        # Sorting by file name is sorting by time, which is what the migrator relies on to apply them in order.
        TIMESTAMP_FORMAT = "%Y%m%d%H%M%S"

        # notes: what the report says about the columns, such as a reference without a foreign key.
        def initialize(name:, clock:, layout:, table: nil, columns: [], notes: [], id: true, timestamps: true,
                       primary_key: [])
          raise Error, format(NAME_MESSAGE, name) unless NAME_PATTERN.match?(name)

          check_table!(table) if table

          @name = name
          @folder = layout.folder(LAYOUT_KIND)
          @clock = clock
          @table = table
          @columns = columns
          @notes = notes
          @id = id
          @timestamps = timestamps
          @primary_key = primary_key
        end

        # Migrations define no constant, so there is nothing to clash with.
        def constant = nil

        def report = @notes

        def files(with_test: false)
          [GeneratedFile.new(path: File.join(@folder, "#{timestamp}_#{@name}.rb"), content: render)]
        end

        private

        def timestamp = @clock.now.utc.strftime(TIMESTAMP_FORMAT)

        def check_table!(table)
          return if RepositoryBlueprint::TABLE_PATTERN.match?(table)

          raise Error, format(RepositoryBlueprint::TABLE_MESSAGE, table)
        end

        def render
          return Blueprint.render(KIND, SOURCE_TEMPLATE, {}) unless @table

          Blueprint.render(KIND, TABLE_TEMPLATE, { table: @table, columns: @columns, options: table_options,
                                                   primary_key: primary_key_columns })
        end

        def table_options
          [("id: false" unless @id), ("timestamps: false" unless @timestamps)].compact.map { ", #{it}" }.join
        end

        # A single key would be a plain column, so only a composite key is written.
        def primary_key_columns
          return nil if @primary_key.size < 2

          @primary_key.map { ":#{it}" }.join(", ")
        end
      end
    end
  end
end
