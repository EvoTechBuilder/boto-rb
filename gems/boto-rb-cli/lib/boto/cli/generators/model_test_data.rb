# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # The values the generated model test builds its valid attributes with, and the checks it runs on them.
      class ModelTestData
        EXAMPLES = {
          "String" => '"x"',
          "Integer" => "1",
          "Float" => "1.5",
          "BigDecimal" => 'BigDecimal("1.5")',
          "Boto::Boolean" => "true",
          "Date" => "Date.new(2026, 1, 1)",
          "Time" => "Time.utc(2026, 1, 1)",
          "Boto::LocalTime" => "Time.utc(2026, 1, 1)",
          "Boto::Json" => '{ "key" => "value" }',
          "Boto::Uuid" => %("#{IdType::EXAMPLE_UUID}"),
          # Spread over lines: the test template indents the continuation lines of a value.
          "Boto::Attachment" => [
            "Boto::Attachment.new(",
            '        service: "local", key: "files/a.png", filename: "a.png",',
            '        content_type: "image/png", size: 1, checksum: "sha256-x"',
            "      )"
          ].join("\n")
        }.freeze
        NUMERIC_TYPES = %w[Integer Float BigDecimal].freeze

        def initialize(fields, ids:)
          @fields = fields
          @ids = ids
        end

        def examples = @fields.map { "#{it.key}: #{example(it)}" }

        def required_keys = @fields.select(&:required?).map(&:key)

        def sized = @fields.select(&:size).map { [it.key, it.size] }

        def numeric_keys = @fields.select { NUMERIC_TYPES.include?(it.type_source) }.map(&:key)

        private

        def example(field) = field.references? ? IdType.example(@ids) : EXAMPLES.fetch(field.type_source)
      end
    end
  end
end
