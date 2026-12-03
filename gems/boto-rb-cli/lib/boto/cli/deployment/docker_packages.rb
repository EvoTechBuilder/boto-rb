# frozen_string_literal: true

module Boto
  module CLI
    module Deployment
      # The system packages the webapi Dockerfile installs for a database driver: headers to build its gem
      # in the build stage, libraries to run it in the final one.
      module DockerPackages
        # libssl-dev: Bundler builds the openssl gem of the lock (a dependency of Falcon) from source.
        BUILD_BASE = %w[build-essential libssl-dev].freeze
        BUILD = {
          postgres: %w[libpq-dev],
          mysql: %w[default-libmysqlclient-dev],
          sqlite: []
        }.freeze
        RUNTIME = {
          postgres: %w[libpq5],
          mysql: %w[libmariadb3],
          sqlite: []
        }.freeze

        def self.build(driver) = [*BUILD_BASE, *BUILD.fetch(driver)]

        def self.runtime(driver) = RUNTIME.fetch(driver)
      end
    end
  end
end
