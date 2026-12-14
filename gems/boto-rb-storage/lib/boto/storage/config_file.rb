# frozen_string_literal: true

module Boto
  module Storage
    # Reads config/storage.yml and checks its shape: names, the service of each one and the Mirror links. The ERB
    # and the markers of missing variables belong to Boto::YamlConfig; the options of a service are checked when
    # the Registry builds it.
    class ConfigFile
      RELATIVE_PATH = File.join("config", "storage.yml")
      NAME_PATTERN = /\A[a-z][a-z0-9_]*\z/
      MIRROR = "Mirror"
      MIRROR_KEYS = %w[service primary mirrors].freeze
      PARSE_MESSAGE = "%<path>s: could not be parsed (%<error>s)"
      EMPTY_MESSAGE = "%<path>s: declares no storage service"
      NAME_MESSAGE = "%<path>s: %<name>s is not a valid name (lowercase letters, digits and _)"
      SERVICE_MESSAGE = "%<path>s: %<name>s needs a service (a String)"
      UNKNOWN_SERVICE_MESSAGE = "%<path>s: %<name>s uses an unknown service %<service>s"
      MIRROR_KEYS_MESSAGE = "%<path>s: %<name>s is a Mirror and takes only service, primary and mirrors, got %<keys>s"
      MIRROR_LIST_MESSAGE = "%<path>s: %<name>s: mirrors must be a non-empty list of service names"
      MIRROR_LINK_MESSAGE = "%<path>s: %<name>s: %<target>s %<reason>s"

      class << self
        # Pure: takes the text, so the rules are tested without a file.
        def parse(text, path:, env:, credentials: nil, env_name: nil)
          data = read(text, path: path, env: env, credentials: credentials, env_name: env_name)
          validate(data, path: path)
        end

        def load(project_dir:, env:, credentials: nil, env_name: nil)
          text = File.read(File.join(project_dir, RELATIVE_PATH), encoding: Encoding::UTF_8)
          parse(text, path: RELATIVE_PATH, env: env, credentials: credentials, env_name: env_name)
        end

        def exist?(project_dir) = File.file?(File.join(project_dir, RELATIVE_PATH))

        private

        def read(text, path:, env:, credentials:, env_name:)
          YamlConfig.load(text, env: env, credentials: credentials, env_name: env_name)
        rescue Psych::Exception, NameError, SyntaxError => error
          raise ConfigError, format(PARSE_MESSAGE, path: path, error: error.class)
        end

        def validate(data, path:)
          raise ConfigError, format(EMPTY_MESSAGE, path: path) unless data.is_a?(Hash) && !data.empty?

          data.each { |name, entry| check_shape(name, entry, path: path) }
          data.each { |name, entry| check_entry(name, entry, data, path: path) }
          freeze_tree(data)
        end

        def check_shape(name, entry, path:)
          raise ConfigError, format(NAME_MESSAGE, path: path, name: name) unless NAME_PATTERN.match?(name.to_s)

          valid = entry.is_a?(Hash) && entry["service"].is_a?(String)
          raise ConfigError, format(SERVICE_MESSAGE, path: path, name: name) unless valid
        end

        def check_entry(name, entry, data, path:)
          return check_mirror(name, entry, data, path: path) if entry["service"] == MIRROR

          check_service(name, entry, path: path)
        end

        def check_service(name, entry, path:)
          Service.lookup(entry["service"])
        rescue UnknownService
          raise ConfigError, format(UNKNOWN_SERVICE_MESSAGE, path: path, name: name, service: entry["service"])
        end

        def check_mirror(name, entry, data, path:)
          extra = entry.keys - MIRROR_KEYS
          unless extra.empty?
            raise ConfigError, format(MIRROR_KEYS_MESSAGE, path: path, name: name, keys: extra.join(", "))
          end

          check_link(name, data, entry["primary"], path: path)
          check_mirrors(name, entry["mirrors"], data, path: path)
        end

        def check_mirrors(name, mirrors, data, path:)
          valid = mirrors.is_a?(Array) && !mirrors.empty?
          raise ConfigError, format(MIRROR_LIST_MESSAGE, path: path, name: name) unless valid

          mirrors.each { |target| check_link(name, data, target, path: path) }
        end

        def check_link(name, data, target, path:)
          reason = link_problem(name, data, target)
          return unless reason

          raise ConfigError, format(MIRROR_LINK_MESSAGE, path: path, name: name, target: target.inspect, reason: reason)
        end

        def link_problem(name, data, target)
          return "is not a service name" unless target.is_a?(String)
          return "cannot be the Mirror itself" if target == name
          return "is not declared in this file" unless data.key?(target)
          return "is a Mirror, and a Mirror cannot be or contain another Mirror" if data[target]["service"] == MIRROR

          nil
        end

        def freeze_tree(data)
          data.to_h { |name, entry| [name, entry.transform_values { |value| freeze_value(value) }.freeze] }.freeze
        end

        def freeze_value(value)
          value.is_a?(Array) ? value.map(&:freeze).freeze : value.freeze
        end
      end
    end
  end
end
