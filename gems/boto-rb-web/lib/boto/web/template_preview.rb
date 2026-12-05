# frozen_string_literal: true

require "securerandom"

module Boto
  module Web
    # Renders one instance's template outside an app, for tests (Boto::Component.render): the registry and the helpers
    # come from the project the class belongs to, and the snapshots of its children are signed with a throwaway key.
    module TemplatePreview
      KEY_BYTES = 32
      NAMESPACE_SEPARATOR = "::"

      def self.render(instance)
        namespace = project_namespace(instance.class)
        helpers = Runtime.project_helpers(namespace)
        snapshot = Snapshot.new(key: SecureRandom.bytes(KEY_BYTES), ttl: Settings::DEFAULT_SNAPSHOT_TTL)
        Renderer.new(snapshot:, registry: Registry.from_namespace(namespace), scope: ->(klass) { ScopedCss.attribute(klass) },
                     helpers: helpers.modules, client_helper_names: helpers.client_helper_names).render(instance)
      end

      # Painel::Views::Orders::Show belongs to Painel; a class named at the top level has no project around it.
      def self.project_namespace(klass)
        raise ArgumentError, "render needs a named class, got #{klass.inspect}" unless klass.name

        root = klass.name.split(NAMESPACE_SEPARATOR).first
        root == klass.name ? Object : Object.const_get(root)
      end
      private_class_method :project_namespace
    end
  end
end
