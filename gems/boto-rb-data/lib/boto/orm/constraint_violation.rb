# frozen_string_literal: true

module Boto
  module Orm
    # Base of the constraint errors; raised when the database rejects a write.
    class ConstraintViolation < Error
    end
  end
end
