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
        kit = UI.kit_of(instance.class)
        # A kit's component has no project around it: only the kit's own components are in reach.
        namespace = kit ? Module.new : project_namespace(instance.class)
        layout = project_layout(instance.class) unless kit
        kits = kit ? [kit] : project_kits(layout)
        renderer(namespace, TemplateLocator.new(layout, kits:), kits).render(instance)
      end

      def self.renderer(namespace, locator, kits)
        helpers = Runtime.project_helpers(namespace)
        snapshot = Snapshot.new(key: SecureRandom.bytes(KEY_BYTES), ttl: Settings::DEFAULT_SNAPSHOT_TTL)
        Renderer.new(snapshot:, registry: Registry.from_namespace(namespace, locator:, kits:),
                     scope: ->(klass) { ScopedCss.attribute(klass, locator) },
                     helpers: helpers.modules, client_helper_names: helpers.client_helper_names)
      end

      # The kits the project's Gemfile declares, as in the boot.
      def self.project_kits(layout) = layout ? UI.for_project(layout.bundle_group, kits: UI.load) : []

      # The layout of the project whose folder holds the class's file, found through the Botofile above it; nil
      # outside a solution (the gem's own fixtures), where templates sit next to the .rb.
      def self.project_layout(klass)
        file = Object.const_source_location(klass.name).first
        botofile = botofile_above(File.dirname(file))
        return unless botofile

        root = File.dirname(botofile)
        project = Boto::Botofile.load(botofile).projects.find { file.start_with?(File.join(root, it.path, "")) }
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
      private_class_method :renderer, :project_kits, :project_namespace, :project_layout, :botofile_above
    end
  end
end
