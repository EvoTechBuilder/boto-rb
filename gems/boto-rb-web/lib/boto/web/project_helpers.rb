# frozen_string_literal: true

module Boto
  module Web
    # The helper modules of a project (src/helpers/), checked at boot: a method name is defined once (not in two
    # modules, not as a series helper), and each client helper compiles to JavaScript.
    class ProjectHelpers
      class Error < StandardError; end

      SERIES_OWNER = "Boto::Web::Helpers"

      attr_reader :modules, :client_helper_names, :client_helpers

      # The module constants of a namespace (Projeto::Helpers), loaded by Zeitwerk.
      def self.from(namespace) = new(namespace.constants.map { namespace.const_get(_1) }.grep(Module))

      def initialize(modules)
        @modules = modules.freeze
        check_extended
        check_names
        @client_helper_names = @modules.flat_map(&:client_helper_names).freeze
        @client_helpers = compile_client_helpers
      end

      private

      def check_extended
        plain = @modules.find { !_1.is_a?(Boto::Helper) }
        raise Error, "#{label(plain)} must extend Boto::Helper" if plain
      end

      def check_names
        owners = Boto::Web::Helpers::NAMES.to_h { [_1, SERIES_OWNER] }
        @modules.each do |mod|
          mod.instance_methods(false).each do |name|
            raise Error, "helper #{name} is defined in #{owners[name]} and in #{label(mod)}" if owners.key?(name)

            owners[name] = label(mod)
          end
        end
      end

      def compile_client_helpers
        @modules.each_with_object({}) do |mod, compiled|
          mod.client_helper_names.each do |name|
            compiled[name] = Compiler::ClientHelper.compile(mod, name, @client_helper_names)
          end
        end.freeze
      end

      def label(mod) = mod.name || mod.inspect
    end
  end
end
