# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      module StorageConfig
        # A service whose gem the project, its refs and the root Gemfile do not declare: the gem is not in the image.
        # Failure: `boto check` exits 1. `allowed_gems` is nil when the project has no Gemfile to check.
        class UndeclaredService
          MESSAGE = "%<path>s uses %<service>s, from \"%<gem>s\", which %<gemfile>s does not declare " \
                    "(nor its refs).\n" \
                    "Add `gem \"%<gem>s\"` to %<gemfile>s and run `boto bundle`."
          GEMFILE = "Gemfile"

          def initialize(project:, services:, allowed_gems:)
            @project = project
            @services = services
            @allowed_gems = allowed_gems
          end

          def failures
            return [] unless @allowed_gems

            service_types.filter_map { undeclared_message(_1) }
          end

          private

          def service_types = @services.data.each_value.map { _1[StorageServices::SERVICE_KEY] }.uniq

          def undeclared_message(service)
            gem = Gemfiles::StorageGems.gem_name(service)
            return if gem.nil? || @allowed_gems.include?(gem)

            gemfile = File.join(@project.path, GEMFILE)
            format(MESSAGE, path: @services.path, service: service, gem: gem, gemfile: gemfile)
          end
        end
      end
    end
  end
end
