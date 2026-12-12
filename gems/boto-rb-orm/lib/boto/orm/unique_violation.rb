# frozen_string_literal: true

module Boto
  module Orm
    # Raised when a unique index rejects a row.
    class UniqueViolation < ConstraintViolation
    end
  end
end
