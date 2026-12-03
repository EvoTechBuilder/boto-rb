# frozen_string_literal: true

module Boto
  module Migration
    module Dsl
      # Names go straight into SQL, so only plain lowercase identifiers pass.
      module Identifier
        FORMAT = /\A[a-z_][a-z0-9_]*\z/

        def self.check!(name)
          raise ArgumentError, "#{name.inspect} is not a valid name, use lowercase letters, digits and _" \
            unless FORMAT.match?(name.to_s)

          name.to_sym
        end

        # Explicit, so add and drop of the same index agree on the name.
        def self.index_name(table, columns)
          "#{table}_#{columns.join("_")}_index"
        end
      end
    end
  end
end
