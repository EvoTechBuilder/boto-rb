# frozen_string_literal: true

require "fileutils"

module Boto
  module CLI
    module Credentials
      # The master key of a project: BOTO_MASTER_KEY from the env (project .env files count), else config/master.key.
      class MasterKey
        FILE_MODE = 0o600

        def initialize(dir, env:, env_name:)
          @dir = dir
          @env = env
          @env_name = env_name
        end

        def fetch
          ::Boto::Credentials::KeySource.key(env: env_values, path: path)
        end

        # Only the owner can read the key file. Called only when there is no key at all.
        def create
          key = ::Boto::Credentials::KeySource.generate
          FileUtils.mkdir_p(File.dirname(path))
          File.open(path, "w", FILE_MODE) { |file| file.write(key) }
          key
        end

        private

        attr_reader :dir, :env, :env_name

        def path = File.join(dir, ::Boto::Credentials::Store::KEY_RELATIVE_PATH)

        # The command's env wins over the project files, as the process env wins at boot.
        def env_values = { **::Boto::Env::Files.read(dir, env_name: env_name), **env.to_h }
      end
    end
  end
end
