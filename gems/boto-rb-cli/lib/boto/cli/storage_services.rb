# frozen_string_literal: true

module Boto
  module CLI
    # The services of a project's config/storage.yml, as the CLI needs them: names, types and Mirror links. The ERB
    # reads no secret (a missing variable or credential becomes a marker), so checks and deploy never need one.
    # The storage gem validates the file again at boot, with the options of each service.
    class StorageServices
      RELATIVE_PATH = File.join("config", "storage.yml")
      SERVICE_KEY = "service"
      ROOT_KEY = "root"
      PRIMARY_KEY = "primary"
      MIRRORS_KEY = "mirrors"
      DISK = "Disk"
      MEMORY = "Memory"
      MIRROR = "Mirror"
      PARSE_MESSAGE = "%<path>s could not be parsed (%<error>s)"
      EMPTY_MESSAGE = "%<path>s declares no storage service"
      SERVICE_MESSAGE = "%<path>s: %<name>s needs a service (a String)"
      MIRRORS_MESSAGE = "%<path>s: %<name>s: mirrors must be a non-empty list of service names"
      LINK_MESSAGE = "%<path>s: %<name>s: %<target>s %<reason>s"

      attr_reader :path, :text, :data, :failures

      def initialize(project:, root:, env:)
        @path = File.join(project.path, RELATIVE_PATH)
        file = File.join(root, @path)
        @text = File.file?(file) ? File.read(file, encoding: Encoding::UTF_8) : nil
        @data, @failures = @text ? parse(@text, env) : [{}, []]
      end

      def present? = !@text.nil?

      def names = @data.keys

      # name => entry, for the services of one type (DISK, MEMORY, MIRROR...).
      def services_of(type) = @data.select { |_name, entry| entry[SERVICE_KEY] == type }

      # The root of each Disk as written in the file (relative to the project, or absolute).
      def disk_roots = services_of(DISK).values.filter_map { _1[ROOT_KEY] if _1[ROOT_KEY].is_a?(String) }

      private

      def parse(text, env)
        data = Boto::YamlConfig.load(text, env: env)
        [data, validate(data)]
      rescue Psych::Exception, NameError, SyntaxError => error
        [{}, [format(PARSE_MESSAGE, path: @path, error: error.message)]]
      end

      def validate(data)
        return [format(EMPTY_MESSAGE, path: @path)] unless data.is_a?(Hash) && data.any?

        shape = data.filter_map { |name, entry| shape_message(name, entry) }
        shape.empty? ? mirror_failures(data) : shape
      end

      def shape_message(name, entry)
        return if entry.is_a?(Hash) && entry[SERVICE_KEY].is_a?(String)

        format(SERVICE_MESSAGE, path: @path, name: name)
      end

      def mirror_failures(data)
        data.flat_map { |name, entry| entry[SERVICE_KEY] == MIRROR ? mirror_links(name, entry, data) : [] }
      end

      def mirror_links(name, entry, data)
        mirrors = entry[MIRRORS_KEY]
        return [format(MIRRORS_MESSAGE, path: @path, name: name)] unless mirrors.is_a?(Array) && mirrors.any?

        [entry[PRIMARY_KEY], *mirrors].filter_map { link_message(name, _1, data) }
      end

      def link_message(name, target, data)
        reason = link_reason(name, target, data)
        format(LINK_MESSAGE, path: @path, name: name, target: target.inspect, reason: reason) if reason
      end

      def link_reason(name, target, data)
        return "is not a service name" unless target.is_a?(String)
        return "cannot be the Mirror itself" if target == name
        return "is not declared in this file" unless data.key?(target)

        "is a Mirror, and a Mirror cannot be or contain another" if data[target][SERVICE_KEY] == MIRROR
      end
    end
  end
end
