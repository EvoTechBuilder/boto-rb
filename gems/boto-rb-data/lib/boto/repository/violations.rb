# frozen_string_literal: true

module Boto
  class Repository
    # Turns the driver's constraint errors into the repository's, naming only the entity: the driver message can
    # carry the offending value.
    module Violations
      def self.translate(entity)
        yield
      rescue Boto::Orm::UniqueViolation
        raise UniqueViolation, "#{entity}: unique constraint violated"
      rescue Boto::Orm::ForeignKeyViolation
        raise ForeignKeyViolation, "#{entity}: foreign key constraint violated"
      end
    end
  end
end
