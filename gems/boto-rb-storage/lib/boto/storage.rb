# frozen_string_literal: true

require "boto"
require "boto/security"
require "marcel"
require "openssl"
require "securerandom"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem_extension(Boto)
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
  end
end

Boto::Storage::Service.register("Memory", Boto::Storage::MemoryService)
Boto::Storage::Service.register("Disk", Boto::Storage::DiskService)
