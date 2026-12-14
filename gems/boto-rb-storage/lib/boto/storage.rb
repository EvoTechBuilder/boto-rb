# frozen_string_literal: true

require "boto"
require "boto/security"
require "marcel"
require "openssl"
require "securerandom"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem_extension(Boto)
# Files that Boto::AutoPlugins loads by path; they define no constant.
loader.ignore("#{__dir__}/auto_plugins")
loader.setup

module Boto
  # File storage: named services, disk and memory services, signed URLs.
  module Storage
    class Error < StandardError; end
    class NotConfigured < Error; end
    class UnknownService < Error; end
    class TypeMismatch < Error; end
    class InvalidKey < Error; end
    class NotFound < Error; end
    class ConfigError < Error; end
    class TransactionError < Error; end

    PLUGIN = :storage
    NOT_CONFIGURED_MESSAGE = "%<project>s has no storage: add config/storage.yml and plugin.use :storage"

    # The Handle of a project's storage plugin: its default service, or the named one of storage.yml.
    def self.handle_of(context, name = nil)
      plugin = context.plugin(PLUGIN) or raise NotConfigured, format(NOT_CONFIGURED_MESSAGE, project: context.name)
      name ? plugin.handle(name) : plugin.default
    end

    # For the tests and the console: the Handle of a booted project, by its folder name (storage_uploads).
    def self.for(project, name = nil)
      handle_of(Object.const_get(Zeitwerk::Inflector.new.camelize(project.to_s, nil)).app, name)
    end
  end
end

[Boto::Operation, Boto::Endpoint, Boto::Middleware].each { _1.include(Boto::Storage::Helpers) }

Boto::Storage::Service.register("Memory", Boto::Storage::MemoryService)
Boto::Storage::Service.register("Disk", Boto::Storage::DiskService)
