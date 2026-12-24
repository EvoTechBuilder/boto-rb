# frozen_string_literal: true

module Boto
  class Job
    module Testing
      # The booted projects whose :jobs plugin has an open database: what the helpers read and write.
      module Projects
        Project = Data.define(:namespace, :plugin, :pool)

        module_function

        # Read from the heap, not from the constants: looking up every constant would load autoloads and warn on
        # deprecated ones.
        def all = ObjectSpace.each_object(Module).filter_map { |namespace| project(namespace) }

        def project(namespace)
          return unless namespace.is_a?(Boto::ProjectApp::Namespace) && namespace.app
          return unless Boto::Database::Connections.registered?(namespace)

          plugin = namespace.app.plugin(:jobs)
          Project.new(namespace:, plugin:, pool: Boto::Database::Connections.for(namespace)) if plugin
        end
      end
    end
  end
end
