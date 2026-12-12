# frozen_string_literal: true

module Boto
  module Orm
    # Raised when a foreign key rejects a write (missing parent or a row still referenced).
    class ForeignKeyViolation < ConstraintViolation
    end
  end
end
