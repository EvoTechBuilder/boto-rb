# frozen_string_literal: true

module Boto
  # Param and schema type for JSON documents. Accepts a Hash or an Array already parsed from the body.
  module Json
    def self.coerce(value)
      value if value.is_a?(Hash) || value.is_a?(Array)
    end
  end
end
