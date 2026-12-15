# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Turns `boto generate storage <project> [s3|r2]` into the project's storage: config/storage.yml with the local
      # and test services (the cloud one, when asked, active), the app.storage lines of the environments and the
      # storage gems in the project's Gemfile. contents maps each path of PATHS to its content, nil when it is missing.
      class StorageBlueprint
        KIND = "storage"
        SERVICES = { "s3" => "amazon", "r2" => "cloudflare" }.freeze
        SERVICE_NAMES = %w[amazon cloudflare mirror].freeze
        LOCAL = "local"
        TEST = "test"
        STORAGE_GEM = "boto-rb-storage"
        CLOUD_GEM = "boto-rb-storage-s3"
        STORAGE_PATH = File.join("config", "storage.yml")
        APP_PATH = File.join("config", "app.rb")
        TEST_APP_PATH = File.join("config", "environments", "test", "app.rb")
        PRODUCTION_APP_PATH = File.join("config", "environments", "production", "app.rb")
        GEMFILE_PATH = "Gemfile"
        PATHS = [APP_PATH, TEST_APP_PATH, PRODUCTION_APP_PATH, GEMFILE_PATH].freeze
        COMMENT = "# "
        COMMENTED_LINE = /^(?=.)/
        NOTE = "run `boto bundle` to install the storage gems"
        UNKNOWN_SERVICE = "unknown storage service %s (use s3 or r2)"
        MISSING_FILE = "%s not found in the project"

        # service: the cloud service of the name (amazon or cloudflare), nil for the local storage only.
        def self.service_for(name)
          return if name.nil?

          SERVICES.fetch(name) { raise Error, format(UNKNOWN_SERVICE, name) }
        end

        def initialize(service:, project:, contents:)
          @service = service
          @project = project
          @contents = contents
        end

        # A storage defines no constant: its files are config.
        def constant = nil

        # The storage has no test file; with_test is accepted so it fits the generator's blueprints.
        def files(with_test: false)
          [storage_file, *config_files, gemfile_file].compact
        end

        def report = gemfile_file ? [NOTE] : []

        private

        def storage_file
          content = Blueprint.render(KIND, "storage.yml.erb", project: @project, services: blocks)
          GeneratedFile.new(path: STORAGE_PATH, content: content)
        end

        def blocks = SERVICE_NAMES.map { service_block(it) }

        # Only the chosen cloud service is active; the others stay as comments for the user to switch on.
        def service_block(name)
          text = Blueprint.render(KIND, "services/#{name}.yml.erb", project: @project)
          name == @service ? text : text.gsub(COMMENTED_LINE, COMMENT)
        end

        def config_files
          [config_file(APP_PATH, "app.storage :#{LOCAL}", create: false),
           config_file(TEST_APP_PATH, "app.storage :#{TEST}", create: true),
           (config_file(PRODUCTION_APP_PATH, "app.storage :#{@service}", create: true) if @service)].compact
        end

        def config_file(path, line, create:)
          content = @contents[path]
          raise Error, format(MISSING_FILE, path) if content.nil? && !create

          updated = ConfigBlock.add(content, line, path)
          return if updated == content

          GeneratedFile.new(path: path, content: updated, update: !content.nil?)
        end

        def gemfile_file
          content = @contents[GEMFILE_PATH] or raise Error, format(MISSING_FILE, GEMFILE_PATH)
          missing = Gemfiles::GemfileEditor.missing_in(content, gem_lines)
          return if missing.empty?

          addition = Gemfiles::GemfileEditor.addition(content, missing)
          GeneratedFile.new(path: GEMFILE_PATH, content: content + addition, update: true)
        end

        def gem_lines
          names = @service ? [STORAGE_GEM, CLOUD_GEM] : [STORAGE_GEM]
          names.to_h { [it, %(gem "#{it}")] }
        end
      end
    end
  end
end
