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
          # A deferred or ON DELETE RESTRICT check fails as a trigger, the same code a user RAISE gets; SQLite's own
          # fixed message (no values in it) tells them apart.
          TRIGGER = 1811
          FOREIGN_KEY_MESSAGE = "FOREIGN KEY constraint failed"

          CLASSES = {
            UNIQUE => UniqueViolation,
            PRIMARY_KEY => UniqueViolation,
            FOREIGN_KEY => ForeignKeyViolation,
            NOT_NULL => NotNullViolation
          }.freeze

          def self.error_class(driver_error)
            return ForeignKeyViolation if foreign_key_trigger?(driver_error)

            CLASSES.fetch(driver_error.code, Error)
          end

          def self.foreign_key_trigger?(driver_error)
            driver_error.code == TRIGGER && driver_error.message.start_with?(FOREIGN_KEY_MESSAGE)
          end
        end
      end
    end
  end
end
