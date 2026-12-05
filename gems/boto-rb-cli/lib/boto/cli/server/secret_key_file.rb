# frozen_string_literal: true

require "securerandom"

module Boto
  module CLI
    class Server
      # Gives each web project of a development run its BOTO_SECRET_KEY, appended to its own .env.development.local, so
      # snapshots and sessions survive a reload and a restart. A project that already has the key keeps it untouched.
      class SecretKeyFile
        VARIABLE = "BOTO_SECRET_KEY"
        FILE = ".env.development.local"
        BYTES = 32
        GENERATE = -> { SecureRandom.hex(BYTES) }

        def initialize(env_name:, process_env:, generate: GENERATE)
          @env_name = env_name
          @process_env = process_env
          @generate = generate
        end

        # projects: the run's projects; only the web ones get a key. Returns the paths of the files that got a new key.
        def write_projects(projects, root:)
          write(projects.select { Boto::Templates.web?(_1.template) }.map { File.join(root, _1.path) })
        end

        # dirs: the folder of each project. Returns the paths of the files that got a new key.
        def write(dirs)
          dirs.reject { key_set?(_1) }.map { append_key(_1) }
        end

        private

        def key_set?(dir)
          value = @process_env[VARIABLE] || Boto::Env::Files.read(dir, env_name: @env_name)[VARIABLE]
          !value.to_s.empty?
        end

        # Only the new line is added: the rest of the user's file is never rewritten.
        def append_key(dir)
          path = File.join(dir, FILE)
          File.write(path, "#{separator(path)}#{VARIABLE}=#{@generate.call}\n", mode: "a")
          path
        end

        def separator(path)
          return "" unless File.file?(path) && File.size(path).positive?

          File.read(path, encoding: Encoding::UTF_8).end_with?("\n") ? "" : "\n"
        end
      end
    end
  end
end
