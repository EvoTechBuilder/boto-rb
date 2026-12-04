# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

module Boto
  module CLI
    module Companion
      class FrontendsTest < Minitest::Test
        SPA = :spa
        DEVELOPMENT = "development"
        PLUGINS_PATH = File.join("config", "plugins.rb")

        Project = Data.define(:name, :template, :path)
        Solution = Data.define(:projects) do
          def project(name) = projects.fetch(name)
        end
        # Stands in for Boto::Boot: the configuration is only the name and environment it was asked for.
        Configured = Data.define(:name, :env_name)
        FakeBoot = Data.define do
          def configuration(name, env_name:) = Configured.new(name: name, env_name: env_name)
        end

        def test_only_the_spas_with_a_plugins_file_are_configured
          Dir.mktmpdir do |root|
            write_plugins(root, "apps/painel")
            solution = Solution.new(projects: { "painel" => project("painel"), "loja" => project("loja") })

            configurations = Frontends.configurations(solution, %w[painel loja], boot: FakeBoot.new, root: root,
                                                                                 env_name: DEVELOPMENT)

            assert_equal({ "painel" => Configured.new(name: "painel", env_name: DEVELOPMENT) }, configurations)
          end
        end

        def test_no_frontend_served_gives_no_configuration
          Dir.mktmpdir do |root|
            solution = Solution.new(projects: {})

            assert_empty Frontends.configurations(solution, [], boot: FakeBoot.new, root: root, env_name: DEVELOPMENT)
          end
        end

        private

        def project(name) = Project.new(name: name, template: SPA, path: File.join("apps", name))

        def write_plugins(root, path)
          FileUtils.mkdir_p(File.join(root, path, "config"))
          File.write(File.join(root, path, PLUGINS_PATH), "")
        end
      end
    end
  end
end
