# frozen_string_literal: true

module Boto
  module Orm
    module Adapters
      class Postgres
        # Classifies by SQLSTATE, the code PostgreSQL gives every error; the message is never read.
        module ErrorTranslation
          UNIQUE_VIOLATION = "23505"
          FOREIGN_KEY_VIOLATION = "23503"
          NOT_NULL_VIOLATION = "23502"

          CLASSES = {
            UNIQUE_VIOLATION => UniqueViolation,
            FOREIGN_KEY_VIOLATION => ForeignKeyViolation,
            NOT_NULL_VIOLATION => NotNullViolation
          }.freeze

          def self.error_class(driver_error)
            return ConnectionError if driver_error.is_a?(PG::ConnectionBad)

            CLASSES.fetch(sqlstate(driver_error), Error)
          end

          def self.sqlstate(driver_error)
            driver_error.result&.error_field(PG::Result::PG_DIAG_SQLSTATE)
          end
        end
      end
    end
  end
end
