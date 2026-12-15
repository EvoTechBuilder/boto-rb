# frozen_string_literal: true

module Boto
  module Storage
    class Registry
      # Turns one entry of config/storage.yml into a service instance. The shape is already checked by ConfigFile;
      # here the markers of missing variables and the options of the service are checked, with the file and the
      # service name in the message.
      class Builder
        MIRROR = ConfigFile::MIRROR
        OPTION_MESSAGE = "%<path>s: %<message>s"

        def initialize(file:, project_dir:)
          @file = file
          @project_dir = project_dir
        end

        # The block resolves the name of a Mirror part to its service (the Registry's fetch).
        def build(name, entry, &)
          check_markers!(name, entry)
          return mirror(name, entry, &) if entry["service"] == MIRROR

          service(name, entry)
        end

        private

        def check_markers!(name, entry)
          YamlConfig.check_block!(entry, path: "#{@file}: #{name}")
        rescue YamlConfig::Error => e
          raise ConfigError, e.message
        end

        def mirror(name, entry, &)
          MirrorService.new(name: name, primary: yield(entry["primary"]), mirrors: entry["mirrors"].map(&))
        rescue ArgumentError => e
          raise ConfigError, format(OPTION_MESSAGE, path: @file, message: e.message)
        end

        def service(name, entry)
          klass = Service.lookup(entry["service"])
          klass.build(name: name, project_dir: @project_dir, **options(entry))
        rescue ArgumentError => e
          raise ConfigError, format(OPTION_MESSAGE, path: @file, message: e.message)
        end

        def options(entry) = entry.except("service").transform_keys(&:to_sym)
      end
    end
  end
end
