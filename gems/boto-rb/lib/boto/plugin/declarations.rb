# frozen_string_literal: true

module Boto
  class Plugin
    # The object Boto::Plugin.configure yields: the plugin calls of a config/plugins.rb file.
    class Declarations
      def initialize(config)
        @config = config
      end

      def use(name, **options)
        @config.declare_plugin(name, **options)
        self
      end

      def rack(middleware, *args, **options, &block)
        location = caller_locations(1, 1).first
        @config.declare_rack(middleware, args: args, options: options, block: block,
                                         location: "#{location.path}:#{location.lineno}")
        self
      end

      def remove(name)
        @config.remove(name)
        self
      end

      def env = @config.env

      def env_name = @config.env_name

      def credentials = @config.credentials
    end
  end
end
