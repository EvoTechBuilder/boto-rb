# frozen_string_literal: true

module Boto
  # Reference to a stored file: the service that holds it and the metadata saved with it. Immutable.
  class Attachment < Data.define(:service, :key, :filename, :content_type, :size, :checksum)
    STRING_FIELDS = %i[service key filename content_type checksum].freeze
    MEMBER_NAMES = members.freeze
    NOT_A_HASH = "Boto::Attachment.from_h needs a Hash"
    MISSING_FIELD = "Boto::Attachment is missing %s"
    UNKNOWN_FIELD = "Boto::Attachment has an unknown field %s"
    INVALID_STRING = "Boto::Attachment %s must be a non-empty String"
    INVALID_SIZE = "Boto::Attachment size must be an Integer >= 0"

    def self.from_h(hash)
      raise ArgumentError, NOT_A_HASH unless hash.is_a?(Hash)

      attrs = hash.transform_keys { |key| key.to_s.to_sym }
      MEMBER_NAMES.each { |name| raise ArgumentError, format(MISSING_FIELD, name) unless attrs.key?(name) }
      attrs.each_key { |name| raise ArgumentError, format(UNKNOWN_FIELD, name) unless MEMBER_NAMES.include?(name) }
      new(**attrs)
    end

    # Data#initialize only checks the names; the types are checked here, before the freeze.
    def initialize(**attrs)
      STRING_FIELDS.each { |name| attrs[name] = validated_string(name, attrs[name]) }
      validate_size!(attrs[:size])
      super
    end

    def to_h
      MEMBER_NAMES.to_h { |name| [name.to_s, public_send(name)] }.freeze
    end

    private

    # -value returns a frozen copy, so the caller's string is never frozen or changed.
    def validated_string(name, value)
      raise ArgumentError, format(INVALID_STRING, name) unless value.is_a?(String) && !value.empty?

      -value
    end

    def validate_size!(size)
      raise ArgumentError, INVALID_SIZE unless size.is_a?(Integer) && size >= 0
    end
  end
end
