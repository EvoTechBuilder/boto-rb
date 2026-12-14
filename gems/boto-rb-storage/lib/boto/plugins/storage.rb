# frozen_string_literal: true

module Boto
  module Plugins
    # Connects the project to the services of its config/storage.yml. The services are built at start, in each
    # worker. The plugin is in the request stack only when a service has no signed_url of its own: then it serves
    # those files at the storage path (see Boto::Storage::FileServer).
    class Storage < Boto::Plugin
      scope :global

      NO_SOURCE_MESSAGE = "storage: needs config/storage.yml in the project"
      HEALTH_CHECK = :storage
      MIRROR = "Mirror"
      SCRIPT_NAME = "SCRIPT_NAME"
      PATH_INFO = "PATH_INFO"
      # Fiber storage: the mount prefix (SCRIPT_NAME) of the request being served, read by the URLs it signs.
      SCRIPT_NAME_KEY = :"boto.storage.script_name"

      attr_reader :default

      def attach(app) = @project = app.title

      def handles_requests? = @serves_files

      # Restores the previous mount prefix, so a request does not leak its SCRIPT_NAME into the next one on this fiber.
      def call(env, app)
        previous = Fiber[SCRIPT_NAME_KEY]
        Fiber[SCRIPT_NAME_KEY] = env[SCRIPT_NAME]
        route(env, app)
      ensure
        Fiber[SCRIPT_NAME_KEY] = previous
      end

      def start
        @registry = build_registry
        @signed_url = build_signed_url if @serves_files
        @handle_options = handle_options.freeze
        @handles = {}
        @default = handle(@registry.default.name)
        build_file_server if @serves_files
      end

      def handle(name)
        service = @registry.fetch(name)
        @handles[service.name] ||= Boto::Storage::Handle.new(service, **@handle_options)
      end

      def health_checks = { HEALTH_CHECK => -> { healthy? } }

      private

      def route(env, app)
        return @file_server.call(env) if env[PATH_INFO].start_with?(@files_prefix)

        app.call(env)
      end

      def configure
        raise ArgumentError, NO_SOURCE_MESSAGE unless project_dir && Boto::Storage::ConfigFile.exist?(project_dir)

        @config = Boto::Storage::ConfigFile.load(project_dir:, env: env || {}, credentials: project_credentials,
                                                 env_name:)
        @serves_files = serves_files?(@config)
      end

      def serves_files?(config)
        config.each_value.any? do |entry|
          entry["service"] != MIRROR && !Boto::Storage::Service.lookup(entry["service"]).method_defined?(:signed_url)
        end
      end

      def build_registry
        Boto::Storage::Registry.new(config: @config, default: app_storage, project_dir:,
                                    path: Boto::Storage::ConfigFile::RELATIVE_PATH)
      end

      # Checked at start, not at configure: a worker reads the secret of its own environment, like :sessions does.
      def build_signed_url
        secret = Boto::Security::SecretKey.secret(env: env || {}, environment: env_name,
                                                  credentials: project_credentials)
        Boto::Storage::SignedUrl.new(secret:, project: @project, path: @registry.path)
      end

      def build_file_server
        @files_prefix = "#{@signed_url.path}/".freeze
        @file_server = Boto::Storage::FileServer.new(signed_url: @signed_url, lookup: method(:lookup_service))
      end

      def handle_options
        { lookup: method(:lookup_service), url_signer: (method(:sign_url) if @serves_files),
          guard: Boto::Storage::TransactionGuard }
      end

      def sign_url(**options) = @signed_url.generate(**options, script_name: Fiber[SCRIPT_NAME_KEY].to_s)

      def lookup_service(name)
        @registry.fetch(name)
      rescue Boto::Storage::UnknownService
        nil
      end

      def healthy?
        @registry.services_in_use.all? { |service| !service.respond_to?(:healthy?) || service.healthy? }
      end
    end
  end
end
