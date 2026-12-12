# frozen_string_literal: true

module Boto
  module Orm
    # Raised when a NOT NULL column receives no value.
    class NotNullViolation < ConstraintViolation
    end
  end
end
