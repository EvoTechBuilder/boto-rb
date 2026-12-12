# frozen_string_literal: true

module Boto
  module Orm
    module Adapters
      class Sqlite
        # Classifies by the extended result code, which the connection turns on; the driver has no names for these.
        module ErrorTranslation
          UNIQUE = 2067
          PRIMARY_KEY = 1555
          FOREIGN_KEY = 787
          NOT_NULL = 1299

          CLASSES = {
            UNIQUE => UniqueViolation,
            PRIMARY_KEY => UniqueViolation,
            FOREIGN_KEY => ForeignKeyViolation,
            NOT_NULL => NotNullViolation
          }.freeze

          def self.error_class(driver_error)
            CLASSES.fetch(driver_error.code, Error)
          end
        end
      end
    end
  end
end
