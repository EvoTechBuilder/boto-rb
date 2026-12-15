# frozen_string_literal: true

require "did_you_mean"

module Boto
  module Database
    # Boto column types, their SQL per adapter, and the checks that run before any DDL.
    module TypeCatalog
      ADAPTERS = %i[postgres sqlite].freeze
      SAME = ->(sql) { ADAPTERS.to_h { [it, sql] } }
      DEFAULT_SIZE = 255

      SQL = {
        string: SAME.call("varchar(%<size>d)"),
        text: SAME.call("text"),
        integer: SAME.call("integer"),
        bigint: { postgres: "bigint", sqlite: "integer" },
        float: SAME.call("double precision"),
        decimal: SAME.call("numeric(%<precision>d,%<scale>d)"),
        boolean: SAME.call("boolean"),
        date: SAME.call("date"),
        time: SAME.call("timestamp"),
        json: { postgres: "jsonb", sqlite: "text" },
        uuid: { postgres: "uuid", sqlite: "varchar(36)" }
      }.freeze

      NUMERIC_OPTIONS = %i[size precision scale].freeze
      COMMON_OPTIONS = %i[null default unique index].freeze
      TYPE_OPTIONS = { string: %i[size], decimal: %i[precision scale] }.freeze
      REQUIRED_OPTIONS = { decimal: %i[precision scale] }.freeze

      # The SQL type of each Boto type, as Postgres and SQLite report it (Boto::Orm::Column#db_type, lowercase). SQLite
      # keeps the declared name, so tables created by older versions may report int, double, tinyint(1) or datetime.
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

        # The options a column takes; the size, precision and scale already went into the SQL type.
        def column_options(options)
          options.except(*NUMERIC_OPTIONS)
        end

        # column is a Boto::Orm::Column. Compares db_type: on SQLite a json column is text, so the logical type
        # cannot tell them apart.
        def compatible?(type, column)
          DB_TYPES.fetch(type, []).any? { it.match?(column.db_type) }
        end

        private

        def unknown_type(type)
          suggestion = DidYouMean::SpellChecker.new(dictionary: SQL.keys.map(&:to_s)).correct(type.to_s).first
          return "unknown type #{type.inspect} (did you mean #{suggestion.to_sym.inspect}?)" if suggestion

          "unknown type #{type.inspect}, use one of: #{SQL.keys.join(', ')}"
        end

        def unknown_options(type, options)
          allowed = TYPE_OPTIONS.fetch(type, []) + COMMON_OPTIONS
          (options.keys - allowed).map { "#{it} is not an option of #{type}" }
        end

        def missing_options(type, options)
          (REQUIRED_OPTIONS.fetch(type, []) - options.keys).map { "#{type} requires #{it}:" }
        end

        def invalid_numbers(options)
          options.slice(*NUMERIC_OPTIONS).filter_map do |key, value|
            next if valid_number?(key, value)

            "#{key} must be #{key == :scale ? 'an Integer >= 0' : 'a positive Integer'}"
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
