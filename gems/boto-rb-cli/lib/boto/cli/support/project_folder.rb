# frozen_string_literal: true

module Boto
  module CLI
    # Answers what is already in a project folder, so the generator can refuse before it writes anything.
    class ProjectFolder
      SCHEMAS_FOLDER = "schemas"
      MODELS_FOLDER = "models"
      # Zeitwerk loads the same relative path in any of these folders as one constant.
      CODE_FOLDERS = Boto::Project::CODE_DIRS
      # config/plugins.rb, or config/app.rb in projects made before it.
      CONFIG_FILES = [File.join("config", "plugins.rb"), File.join("config", "app.rb")].freeze
      AUTH_PLUGIN = /^\s*(?:plugin|app)\.use\s+:auth\b/

      def initialize(dir)
        @dir = dir
      end

      def schema?(reference) = File.file?(File.join(@dir, SCHEMAS_FOLDER, "#{reference}.rb"))

      def model?(name) = File.file?(File.join(@dir, MODELS_FOLDER, "#{name}.rb"))

      def auth_enabled?
        CONFIG_FILES.map { File.join(@dir, _1) }.any? { File.file?(_1) && AUTH_PLUGIN.match?(File.read(_1)) }
      end

      # The path, under the project, of a file in another code folder that would define the same constant.
      def clashing_path(file)
        folder, relative = file.path.split(File::SEPARATOR, 2)
        return unless CODE_FOLDERS.include?(folder)

        (CODE_FOLDERS - [folder]).map { File.join(_1, relative) }.find { File.exist?(File.join(@dir, _1)) }
      end
    end
  end
end
