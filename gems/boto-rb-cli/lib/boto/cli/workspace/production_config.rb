# frozen_string_literal: true

require "stringio"

module Boto
  module CLI
    module Workspace
      # Evaluates a project's production configuration for boto check. A key that production lacks (it lives only in a
      # developer's .env files) is read from the development files of the project, then of the solution, and passed on
      # as a process value, so the plugin options that read it can still be checked.
      class ProductionConfig
        Result = Data.define(:config, :fallback_keys)

        PRODUCTION = Gemfiles::GemCheck::PRODUCTION
        FALLBACK_ENV_NAME = "development"
        # Each fallback key is one more boot; the limit stops a config that keeps asking for keys.
        MAX_FALLBACKS = 50

        def initialize(plan, root:, env: ENV)
          @plan = plan
          @root = root
          @env = env
          @configurations = {}
          @fallbacks = {}
        end

        # Returns the production Configuration and the keys that came from the development files. Memoized per project.
        def configuration(name)
          @configurations[name] ||= build_result(name)
        end

        # Yields the production app of the project; its boot is shut down after the block.
        def with_app(name)
          boot, app = discover(name) { |found| open_app(name, found) }
          yield app
        ensure
          boot&.shutdown
        end

        private

        def build_result(name)
          config = discover(name) { |found| boot_for(found).configuration(name, env_name: PRODUCTION) }
          Result.new(config:, fallback_keys: fallbacks_of(name).keys.freeze)
        end

        # Runs the block with the fallbacks found so far. A KeyError with a development value adds it and runs again.
        # The fallbacks are kept per project, so a later read starts with the keys an earlier one found.
        def discover(name)
          attempts = 0
          begin
            yield fallbacks_of(name)
          rescue KeyError => e
            attempts += 1
            value = attempts <= MAX_FALLBACKS ? fallback_value(name, e.key) : nil
            raise unless value

            @fallbacks[name] = fallbacks_of(name).merge(e.key => value)
            retry
          end
        end

        def fallbacks_of(name) = @fallbacks.fetch(name, {})

        def open_app(name, extras)
          boot = boot_for(extras)
          [boot, boot.app(name, start: false, env_name: PRODUCTION)]
        rescue StandardError
          boot&.shutdown
          raise
        end

        def boot_for(extras)
          Boto::Boot.new(@plan, root: @root, env: @env, process_env: @env.to_h.merge(extras),
                                warn_output: StringIO.new)
        end

        # The project's development files win over the solution's.
        def fallback_value(name, key)
          [project_dir(name), @root].each do |dir|
            value = Boto::Env::Files.read(dir, env_name: FALLBACK_ENV_NAME)[key]
            return value if value
          end
          nil
        end

        def project_dir(name) = File.join(@root, @plan.project(name).path)
      end
    end
  end
end
