# frozen_string_literal: true

require "securerandom"

module Boto
  class Repository
    module Mapping
      # Ids the repository generates before the INSERT. Integer ids come from the database, so they have no generator.
      module IdGenerator
        GENERATORS = {
          uuid_v7: -> { SecureRandom.uuid_v7 },
          uuid_v4: -> { SecureRandom.uuid }
        }.freeze

        module_function

        def for(ids) = GENERATORS[ids]
      end
    end
  end
end
