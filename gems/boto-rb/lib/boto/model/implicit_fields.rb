# frozen_string_literal: true

module Boto
  class Model
    # Columns the model adds itself. None is required: the Repository generates the id and the timestamps.
    module ImplicitFields
      ID_TYPES = { integer: Integer, uuid_v7: Boto::Uuid, uuid_v4: Boto::Uuid }.freeze
      TIMESTAMP_NAMES = %i[created_at updated_at].freeze

      # Order matches the proposal: id first, timestamps last.
      # The ids type is checked even without an id, so a bad ids: still fails at compile.
      def self.build(declared:, ids:, timestamps:, id:)
        type = id_type(ids)
        implicit_id = id ? [FieldDeclaration.build(:id, type, required: false, existing: declared)] : []
        stamps = timestamps ? timestamp_definitions(declared) : []
        [*implicit_id, *declared, *stamps]
      end

      def self.id_type(ids)
        ID_TYPES.fetch(ids) { raise ArgumentError, "ids must be one of: #{ID_TYPES.keys.join(', ')}" }
      end

      # With an application time zone other than UTC, the timestamps follow it, as a LocalTime field does.
      def self.timestamp_type = Boto::TimeZone.application.utc? ? Time : Boto::LocalTime

      def self.timestamp_definitions(declared)
        TIMESTAMP_NAMES.map do |name|
          FieldDeclaration.build(name, timestamp_type, required: false, existing: declared)
        end
      end

      private_class_method :timestamp_definitions
    end
  end
end
