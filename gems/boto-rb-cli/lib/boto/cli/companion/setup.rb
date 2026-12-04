# frozen_string_literal: true

module Boto
  module CLI
    module Companion
      # The object the define block receives: it keeps the port and the app until #definition validates them.
      class Setup
        attr_reader :name

        def initialize(name)
          @name = name
          @port = nil
          @app_block = nil
        end

        def port(env:, default:)
          @port = { env: env, default: default }
        end

        def app(&block)
          @app_block = block
        end

        def definition
          raise ArgumentError, "companion :#{name} needs port(env:, default:)" unless @port
          raise ArgumentError, "companion :#{name} needs app { |context| ... }" unless @app_block
          raise ArgumentError, "companion :#{name} default port must be an Integer" unless default_port_integer?

          Definition.new(name: name, env: @port[:env], default: @port[:default], app_block: @app_block)
        end

        private

        def default_port_integer? = @port[:default].is_a?(Integer)
      end
    end
  end
end
