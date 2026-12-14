# frozen_string_literal: true

require "stringio"

module Boto
  module Storage
    # Writes every file to the primary and to each mirror; reads, checks and signs only from the primary.
    # The name is the primary's, so Attachments keep pointing at it even if the mirror leaves the config.
    class MirrorService < Service
      INVALID_PRIMARY = "storage mirror %s: primary must be a storage service, got %s"
      INVALID_MIRRORS = "storage mirror %s: mirrors must be a non-empty list of storage services"
      NESTED_MIRROR = "storage mirror %s: a mirror cannot be or contain another mirror"

      attr_reader :mirror_name

      def initialize(name:, primary:, mirrors:)
        @mirror_name = name
        check_services!(primary, mirrors)
        super(name:)
        @primary = primary
        @mirrors = mirrors.dup.freeze
      end

      def name = @primary.name

      def prefix = @primary.prefix

      def url_expires_in = @primary.url_expires_in

      def path = @primary.path

      # Reads the content once so each target gets its own StringIO; mirrors run in parallel.
      # shortcut: the whole file sits in memory while it is written (fine under app.uploads max_size), stream it
      # through a Tempfile if large writes ever go through a Mirror.
      def write(key, io, content_type:, checksum:)
        content = read_content(io)
        @primary.write(key, StringIO.new(content), content_type:, checksum:)
        write_mirrors(key, content, content_type:, checksum:)
      end

      def open(key) = @primary.open(key)

      def exist?(key) = @primary.exist?(key)

      def delete(key)
        services.each { |service| service.delete(key) }
        true
      end

      def signed_url(key, **options) = @primary.signed_url(key, **options)

      def respond_to?(method_name, include_all = false)
        return @primary.respond_to?(:signed_url) if method_name.to_sym == :signed_url

        super
      end

      private

      def services = [@primary, *@mirrors]

      def read_content(io)
        io.rewind
        io.read.b
      end

      def write_mirrors(key, content, **metadata)
        Boto.concurrently(*@mirrors.map { |mirror| -> { mirror.write(key, StringIO.new(content), **metadata) } })
      rescue StandardError
        discard_everywhere(key)
        raise
      end

      # Best effort: a target that never got the file may fail to delete it.
      def discard_everywhere(key)
        services.each do |service|
          service.delete(key)
        rescue StandardError
          next
        end
      end

      def check_services!(primary, mirrors)
        raise ArgumentError, format(INVALID_PRIMARY, @mirror_name, primary.class) unless primary.is_a?(Service)
        raise ArgumentError, format(INVALID_MIRRORS, @mirror_name) unless valid_mirrors?(mirrors)
        raise ArgumentError, format(NESTED_MIRROR, @mirror_name) if [primary, *mirrors].any?(MirrorService)
      end

      def valid_mirrors?(mirrors)
        mirrors.is_a?(Array) && !mirrors.empty? && mirrors.all?(Service)
      end
    end
  end
end
