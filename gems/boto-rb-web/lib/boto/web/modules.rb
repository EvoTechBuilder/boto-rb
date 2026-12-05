# frozen_string_literal: true

module Boto
  module Web
    # The browser module of each component and view of a project: compiled on the first request, kept per class.
    class Modules
      # client_helpers: the project's client helpers, name => compiled arrow (ProjectHelpers#client_helpers).
      def initialize(registry:, scope: nil, client_helpers: {})
        @registry = registry
        @scope = scope
        @client_helpers = client_helpers
        @classes = (registry.components + registry.views).to_h { [_1.name, _1] }.freeze
        @sources = {}
        @mutex = Mutex.new
      end

      # nil for a name the registry does not hold: a URL never reaches the compiler with an arbitrary constant.
      def fetch(class_name)
        klass = @classes[class_name] or return nil

        @mutex.synchronize { @sources[klass] ||= compile(klass) }
      end

      # Forgets every compiled module, for the reload of development.
      def clear
        @mutex.synchronize { @sources.clear }
      end

      private

      def compile(klass)
        Compiler::ModuleWriter.new(klass, registry: @registry, scope: @scope&.call(klass),
                                          client_helpers: @client_helpers).source
      end
    end
  end
end
