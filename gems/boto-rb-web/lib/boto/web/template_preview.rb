# frozen_string_literal: true

require "securerandom"

module Boto
  module Web
    # Renders one instance's template outside an app, for tests (Boto::Component.render): the registry and the helpers
    # come from the project the class belongs to, and the snapshots of its children are signed with a throwaway key.
    module TemplatePreview
      KEY_BYTES = 32
      NAMESPACE_SEPARATOR = "::"
      BOTOFILE = "Botofile"

      def self.render(instance)
        namespace = project_namespace(instance.class)
        helpers = Runtime.project_helpers(namespace)
        locator = TemplateLocator.new(project_layout(instance.class))
        snapshot = Snapshot.new(key: SecureRandom.bytes(KEY_BYTES), ttl: Settings::DEFAULT_SNAPSHOT_TTL)
        Renderer.new(snapshot:, registry: Registry.from_namespace(namespace, locator:),
                     scope: ->(klass) { ScopedCss.attribute(klass, locator) },
                     helpers: helpers.modules, client_helper_names: helpers.client_helper_names).render(instance)
      end

      # The layout of the project whose folder holds the class's file, found through the Botofile above it; nil
      # outside a solution (the gem's own fixtures), where templates sit next to the .rb.
      def self.project_layout(klass)
        file = Object.const_source_location(klass.name).first
        botofile = botofile_above(File.dirname(file))
        return unless botofile

        root = File.dirname(botofile)
        project = Boto::Botofile.load(botofile).projects.find { file.start_with?(File.join(root, _1.path, "")) }
        project && Boto::ProjectLayout.new(project, dir: File.join(root, project.path))
      end

      def self.botofile_above(dir)
        loop do
          path = File.join(dir, BOTOFILE)
          return path if File.file?(path)

          parent = File.dirname(dir)
          return if parent == dir

          dir = parent
        end
      end

      # Painel::Orders::Show belongs to Painel; a class named at the top level has no project around it.
      def self.project_namespace(klass)
        raise ArgumentError, "render needs a named class, got #{klass.inspect}" unless klass.name

        root = klass.name.split(NAMESPACE_SEPARATOR).first
        root == klass.name ? Object : Object.const_get(root)
      end
      private_class_method :project_namespace, :project_layout, :botofile_above
    end
  end
end
