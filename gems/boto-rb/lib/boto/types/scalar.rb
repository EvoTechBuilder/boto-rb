# frozen_string_literal: true

require "bigdecimal"

module Boto
  module Types
    # A scalar type: coercion, restrictions, dump and JSON Schema, driven by a DEFINITIONS entry.
    class Scalar
      Definition = Data.define(:coercer, :message, :json, :dumper, :unit)

      IDENTITY = ->(value) { value }
      DATE_DUMPER = ->(value) { value.iso8601 }
      TIME_DUMPER = ->(value) { value.iso8601(3) }
      # Decimal goes out as a string so clients never lose precision to a binary float.
      DECIMAL_DUMPER = ->(value) { value.to_s("F") }
      STRING_JSON = { "type" => "string" }.freeze
      DATE_JSON = { "type" => "string", "format" => "date" }.freeze
      TIME_JSON = { "type" => "string", "format" => "date-time" }.freeze
      # A lambda: the schema is built at boot, and the application zone is only final after the configuration.
      LOCAL_TIME_JSON = lambda {
        TIME_JSON.merge("x-boto-time-zone" => Boto::TimeZone.application.name).freeze
      }
      LOCAL_TIME_DUMPER = ->(value) { Boto::TimeZone.current.at(value).iso8601(3) }
      DECIMAL_JSON = { "type" => "string", "format" => "decimal" }.freeze
      UUID_JSON = { "type" => "string", "format" => "uuid" }.freeze
      # A type array is valid in OpenAPI 3.1 and 3.2 (JSON Schema 2020-12), so no version switch is needed.
      JSON_JSON = { "type" => %w[object array].freeze }.freeze
      # Schemas refuse Boto::Attachment, so this only describes it for the Model and never reaches OpenAPI.
      ATTACHMENT_JSON = { "type" => "object" }.freeze

      DEFINITIONS = {
        String => Definition.new(
          coercer: Coercion.method(:string), message: "must be a String",
          json: STRING_JSON, dumper: IDENTITY, unit: :characters
        ),
        Integer => Definition.new(
          coercer: Coercion.method(:integer), message: "must be an Integer",
          json: { "type" => "integer" }.freeze, dumper: IDENTITY, unit: :number
        ),
        Float => Definition.new(
          coercer: Coercion.method(:float), message: "must be a Float",
          json: { "type" => "number" }.freeze, dumper: IDENTITY, unit: :number
        ),
        BigDecimal => Definition.new(
          coercer: Coercion.method(:decimal), message: "must be a decimal",
          json: DECIMAL_JSON, dumper: DECIMAL_DUMPER, unit: :number
        ),
        Boto::Uuid => Definition.new(
          coercer: Coercion.method(:uuid), message: "must be a UUID",
          json: UUID_JSON, dumper: IDENTITY, unit: nil
        ),
        Boto::Json => Definition.new(
          coercer: Coercion.method(:json), message: "must be a JSON object or array",
          json: JSON_JSON, dumper: IDENTITY, unit: nil
        ),
        Boto::Boolean => Definition.new(
          coercer: Coercion.method(:boolean), message: "must be a boolean",
          json: { "type" => "boolean" }.freeze, dumper: IDENTITY, unit: nil
        ),
        Boto::Attachment => Definition.new(
          coercer: Coercion.method(:attachment), message: "must be a Boto::Attachment",
          json: ATTACHMENT_JSON, dumper: IDENTITY, unit: nil
        ),
        Date => Definition.new(
          coercer: Coercion.method(:date), message: "must be a date (YYYY-MM-DD)",
          json: DATE_JSON, dumper: DATE_DUMPER, unit: nil
        ),
        Time => Definition.new(
          coercer: Coercion.method(:time), message: "must be a date-time (ISO 8601 with time zone)",
          json: TIME_JSON, dumper: TIME_DUMPER, unit: nil
        ),
        Boto::LocalTime => Definition.new(
          coercer: Coercion.method(:local_time), message: "must be a date-time (ISO 8601)",
          json: LOCAL_TIME_JSON, dumper: LOCAL_TIME_DUMPER, unit: nil
        )
      }.freeze

      attr_reader :json_schema

      def self.build(definition, min: nil, max: nil, enum: nil, pattern: nil, digits: nil)
        enum_rules = enum.nil? ? nil : Enum.new(enum, definition)
        constraints = Constraints.new(unit: definition.unit, min:, max:, pattern:, enum: enum_rules, digits:)
        new(definition, constraints)
      end

      def initialize(definition, constraints)
        @definition = definition
        @constraints = constraints
        json = definition.json.respond_to?(:call) ? definition.json.call : definition.json
        @json_schema = json.merge(constraints.json_keywords).freeze
        freeze
      end

      def coerce(value)
        coerced = @definition.coercer.call(value)
        raise Invalid.single(@definition.message) if coerced.nil?

        message = @constraints.violation(coerced)
        raise Invalid.single(message) if message

        coerced
      end

      def dump(value)
        @definition.dumper.call(value)
      end
    end
  end
end
