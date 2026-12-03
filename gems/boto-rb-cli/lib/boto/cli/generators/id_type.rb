# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # The id type of a project as the generator sees it: uuid ids turn the id columns and their examples into uuids.
      module IdType
        UUID_IDS = %i[uuid_v7 uuid_v4].freeze
        EXAMPLE_UUID = "0190f5a0-0000-7000-8000-000000000001"
        EXAMPLE_INTEGER = "1"

        def self.uuid?(ids) = UUID_IDS.include?(ids)

        def self.example(ids) = uuid?(ids) ? %("#{EXAMPLE_UUID}") : EXAMPLE_INTEGER
      end
    end
  end
end
