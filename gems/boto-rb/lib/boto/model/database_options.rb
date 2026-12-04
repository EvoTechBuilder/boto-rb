# frozen_string_literal: true

module Boto
  class Model
    # Options that only shape the database column. Checked at declaration, so a bad one fails at boot.
    # precision and scale are checked by Types::DecimalDigits, since they also constrain the values.
    module DatabaseOptions
      def self.validate!(type, text:)
        raise ArgumentError, "text must be true or false" unless [true, false].include?(text)
        raise ArgumentError, "text is only supported for String" if text && type != String
      end
    end
  end
end
