# frozen_string_literal: true

require "zeitwerk"

module Boto
  module Web
    module UI
      # Loads a kit's src/components folder under Boto::UI::<Name>::Components. The namespace modules are created
      # here: the kit's own files open them by their full name, so they must exist before the loader reads them.
      class ComponentsLoader
        def initialize(kit)
          @kit = kit
        end

        # Nil when the kit has no components folder; else the loader, which has loaded every file of it.
        def mount
          return unless File.directory?(@kit.components_root)

          loader = Zeitwerk::Loader.new
          loader.push_dir(@kit.components_root, namespace: components_module)
          loader.setup
          loader.eager_load
          loader
        end

        private

        def components_module
          @kit.components_namespace_name.split("::").reduce(Object) { |parent, name| ensure_module(parent, name) }
        end

        def ensure_module(parent, name)
          return parent.const_get(name, false) if parent.const_defined?(name, false)

          parent.const_set(name, Module.new)
        end
      end
    end
  end
end
