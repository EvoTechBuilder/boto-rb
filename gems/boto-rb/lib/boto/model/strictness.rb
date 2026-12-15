# frozen_string_literal: true

require "bigdecimal"

module Boto
  class Model
    # The values each declared type accepts as they are. Nothing is converted: "12" is not an Integer here.
    module Strictness
      MESSAGES = {
        String => "must be a String",
        Integer => "must be an Integer",
        Float => "must be a Float",
        BigDecimal => "must be a BigDecimal",
        Boto::Uuid => "must be a lowercase UUID",
        Boto::Json => "must be a Hash or an Array",
        Boto::Boolean => "must be true or false",
        Boto::Attachment => "must be a Boto::Attachment",
        Date => "must be a Date",
        Time => "must be a Time",
        Boto::LocalTime => "must be a Time"
      }.freeze

      # Types whose Ruby class does not say what they accept, so they need their own check.
      CUSTOM_CHECKS = {
        Boto::Uuid => ->(value) { Boto::Uuid.valid?(value) },
        Boto::Json => ->(value) { value.is_a?(Hash) || value.is_a?(Array) },
        Boto::Boolean => ->(value) { value.equal?(true) || value.equal?(false) },
        Boto::LocalTime => ->(value) { value.is_a?(Time) }
      }.freeze

      def self.accepts?(type, value)
        check = CUSTOM_CHECKS[type]
        check ? check.call(value) : value.is_a?(type)
      end
    end
  end
end
