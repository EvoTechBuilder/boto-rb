# frozen_string_literal: true

require "did_you_mean"

module Boto
  module Database
    # Boto column types, their SQL per adapter, and the checks that run before any DDL.
    module TypeCatalog
      ADAPTERS = %i[postgres sqlite mysql].freeze
      SAME = ->(sql) { ADAPTERS.to_h { [_1, sql] } }
      DEFAULT_SIZE = 255

      SQL = {
        string: SAME.("varchar(%<size>d)"),
        text: SAME.("text"),
        integer: { postgres: "integer", sqlite: "integer", mysql: "int" },
        bigint: { postgres: "bigint", sqlite: "integer", mysql: "bigint" },
        float: { postgres: "double precision", sqlite: "double precision", mysql: "double" },
        decimal: { postgres: "numeric(%<precision>d,%<scale>d)", sqlite: "numeric(%<precision>d,%<scale>d)",
                   mysql: "decimal(%<precision>d,%<scale>d)" },
        boolean: { postgres: "boolean", sqlite: "boolean", mysql: "tinyint(1)" },
        date: SAME.("date"),
        time: { postgres: "timestamp", sqlite: "timestamp", mysql: "datetime" },
        json: { postgres: "jsonb", sqlite: "text", mysql: "json" },
        uuid: { postgres: "uuid", sqlite: "varchar(36)", mysql: "char(36)" }
      }.freeze

      NUMERIC_OPTIONS = %i[size precision scale].freeze
      COMMON_OPTIONS = %i[null default unique index].freeze
      TYPE_OPTIONS = { string: %i[size], decimal: %i[precision scale] }.freeze
      REQUIRED_OPTIONS = { decimal: %i[precision scale] }.freeze

      # Sequel's :type for each Boto type. shortcut: compares only Sequel's :type, so text/string and json/string
      # look alike; upgrade to comparing :db_type if the boot check misses a real mismatch.
      SCHEMA_TYPES = {
        string: %i[string], text: %i[string], integer: %i[integer], bigint: %i[integer], float: %i[float],
        decimal: %i[decimal], boolean: %i[boolean], date: %i[date], time: %i[datetime time],
        json: %i[json string], uuid: %i[string]
      }.freeze

      # Sequel's :db_type, as Postgres, SQLite and MySQL report it. A column with no :db_type falls back to SCHEMA_TYPES.
      DB_TYPES = {
        string: [/\A(varchar|character varying)/], text: [/\Atext\z/], integer: [/\A(integer|int)\z/],
        bigint: [/\A(bigint|integer)\z/], float: [/\A(double precision|double)\z/],
        decimal: [/\A(numeric|decimal)(\(|\z)/], boolean: [/\A(boolean|tinyint\(1\))\z/], date: [/\Adate\z/],
        time: [/\A(timestamp|datetime)/], json: [/\A(jsonb|json|text)\z/],
        uuid: [/\A(uuid|char\(36\)|varchar\(36\))\z/]
      }.freeze

      class << self
        # Raises ArgumentError with every problem found in the type and its options.
        def check!(type, options)
          messages = validate(type, options)
          raise ArgumentError, messages.join("; ") if messages.any?
        end

        def validate(type, options)
          return [unknown_type(type)] unless SQL.key?(type)

          unknown_options(type, options) + missing_options(type, options) + invalid_numbers(options)
        end

        def sql_type(type, adapter, options = {})
          check!(type, options)
          template = SQL.fetch(type).fetch(adapter) { raise ArgumentError, "#{adapter} is not a supported adapter" }
          format(template, size: DEFAULT_SIZE, **options.slice(*NUMERIC_OPTIONS))
        end

        # The options Sequel's column takes; the size, precision and scale already went into the SQL type.
        def column_options(options)
          options.except(*NUMERIC_OPTIONS)
        end

        # column is a Sequel schema entry, e.g. db.schema(table).find { ... }.last.
        def compatible?(type, column)
          return SCHEMA_TYPES.fetch(type, []).include?(column[:type]) unless column[:db_type]

          # SQLite reports the declared type in uppercase, e.g. INTEGER.
          DB_TYPES.fetch(type, []).any? { _1.match?(column[:db_type].downcase) }
        end

        private

        def unknown_type(type)
          suggestion = DidYouMean::SpellChecker.new(dictionary: SQL.keys.map(&:to_s)).correct(type.to_s).first
          return "unknown type #{type.inspect} (did you mean #{suggestion.to_sym.inspect}?)" if suggestion

          "unknown type #{type.inspect}, use one of: #{SQL.keys.join(", ")}"
        end

        def unknown_options(type, options)
          allowed = TYPE_OPTIONS.fetch(type, []) + COMMON_OPTIONS
          (options.keys - allowed).map { "#{_1} is not an option of #{type}" }
        end

        def missing_options(type, options)
          (REQUIRED_OPTIONS.fetch(type, []) - options.keys).map { "#{type} requires #{_1}:" }
        end

        def invalid_numbers(options)
          options.slice(*NUMERIC_OPTIONS).filter_map do |key, value|
            next if valid_number?(key, value)

            "#{key} must be #{key == :scale ? "an Integer >= 0" : "a positive Integer"}"
          end
        end

        def valid_number?(key, value)
          return false unless value.is_a?(Integer)

          key == :scale ? !value.negative? : value.positive?
        end
      end
    end
  end
end
