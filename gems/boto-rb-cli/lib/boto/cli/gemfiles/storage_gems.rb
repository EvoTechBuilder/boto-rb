# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # The gem that registers each storage service of config/storage.yml. A service type this table does not know
      # may come from a gem of its own, so the check leaves it alone.
      class StorageGems
        GEMS = {
          Boto::CLI::StorageServices::DISK => "boto-rb-storage",
          Boto::CLI::StorageServices::MEMORY => "boto-rb-storage",
          Boto::CLI::StorageServices::MIRROR => "boto-rb-storage",
          "S3" => "boto-rb-storage-s3",
          "R2" => "boto-rb-storage-s3"
        }.freeze

        def self.gem_name(service) = GEMS[service]
      end
    end
  end
end
