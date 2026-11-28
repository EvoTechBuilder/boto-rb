# frozen_string_literal: true

module Boto
  # Param and schema type for UUIDs in the canonical 8-4-4-4-12 form. Input is case-insensitive
  # and normalized to lowercase.
  module Uuid
    INPUT_FORMAT = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
    CANONICAL_FORMAT = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/

    def self.coerce(value)
      value.downcase if value.is_a?(String) && INPUT_FORMAT.match?(value)
    end

    def self.valid?(value)
      value.is_a?(String) && CANONICAL_FORMAT.match?(value)
    end
  end
end
