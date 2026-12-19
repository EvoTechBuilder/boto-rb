# frozen_string_literal: true

module Boto
  module CLI
    module Workspace
      # Answers what is already in a project folder, so the generator can refuse before it writes anything.
      class ProjectFolder
        # config/plugins.rb, or config/app.rb in projects made before it.
        CONFIG_FILES = [File.join("config", "plugins.rb"), File.join("config", "app.rb")].freeze
        MIGRATION_GLOB = "*.rb"
        MIGRATION_VERSION = /\A\d{14}(?=_)/
        VERSION_PARTS = "a4a2a2a2a2a2"

        def initialize(dir, layout:)
          @dir = dir
          @layout = layout
        end

        # The content of a file of the project, or nil when it does not exist.
        def read(relative)
          path = File.join(@dir, relative)
          File.file?(path) ? File.read(path, encoding: Encoding::UTF_8) : nil
        end

        def schema?(reference) = File.file?(File.join(@dir, @layout.folder(:schemas), "#{reference}.rb"))

        def model?(name) = File.file?(File.join(@dir, @layout.folder(:models), "#{name}.rb"))

        # Whether a migration of the project creates the table, which is where a foreign key can point.
        def table_created?(table)
          pattern = /^\s*create_table :#{table}\b/
          Dir.glob(File.join(@dir, @layout.folder(:migrations), "*.rb")).any? { pattern.match?(File.read(it, encoding: Encoding::UTF_8)) }
        end

        # The time of the newest migration, from the version that starts its file name; nil without migrations.
        def latest_migration_time
          version = Dir.glob(MIGRATION_GLOB, base: File.join(@dir, @layout.folder(:migrations)))
                       .filter_map { it[MIGRATION_VERSION] }.max
          version && Time.utc(*version.unpack(VERSION_PARTS).map(&:to_i))
        end

        def auth_enabled? = plugin_enabled?(:auth)

        # Whether a config file of the project turns the plugin on with plugin.use (or app.use in older projects).
        def plugin_enabled?(name)
          pattern = /^\s*(?:plugin|app)\.use\s+:#{name}\b/
          CONFIG_FILES.map { File.join(@dir, it) }.any? { File.file?(it) && pattern.match?(File.read(it, encoding: Encoding::UTF_8)) }
        end

        # The path, under the project, of a file in another code folder that would define the same constant.
        def clashing_path(file)
          kind, relative = code_kind_of(file.path)
          return unless kind

          (ProjectLayout::CODE_KINDS - [kind]).map { File.join(@layout.folder(it), relative) }
                                              .find { File.exist?(File.join(@dir, it)) }
        end

        private

        # Zeitwerk loads the same relative path in any of the code folders as one constant.
        def code_kind_of(path)
          kind = ProjectLayout::CODE_KINDS.find { path.start_with?("#{@layout.folder(it)}/") }
          return unless kind

          [kind, path.delete_prefix("#{@layout.folder(kind)}/")]
        end
      end
    end
  end
end
