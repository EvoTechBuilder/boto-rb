# frozen_string_literal: true

module Boto
  module Orm
    module Adapters
      # Raises the database errors with fixed messages: a driver message can carry the value that failed.
      module Failure
        MESSAGES = {
          UniqueViolation => "unique constraint violated",
          ForeignKeyViolation => "foreign key constraint violated",
          NotNullViolation => "not null constraint violated",
          ConnectionError => "database connection lost",
          Error => "database query failed"
        }.freeze

        # Called from a rescue; `cause: nil` keeps the driver error (and its message) out of the chain.
        def self.raise_for(error_class)
          raise error_class, MESSAGES.fetch(error_class), cause: nil
        end

        # Only the driver's class: its message can carry the URL or the password.
        def self.raise_connection_failed(driver_error)
          raise ConnectionError.new("could not connect (#{driver_error.class})"), cause: nil
        end
      end
    end
  end
end
