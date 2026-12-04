# frozen_string_literal: true

module Boto
  module CLI
    module Companion
      # The configurations of the spas served by Vite that have config/plugins.rb, by name. The configuration is read
      # without loading the spa's code or starting its plugins, and the spas without the file have none to read.
      module Frontends
        module_function

        # names: the frontends the run serves; boot: a Boto::Boot of the solution.
        def configurations(solution, names, boot:, root:, env_name:)
          names.map { solution.project(_1) }
               .select { Frontend::AppFile.with_app?(_1, root: root) }
               .to_h { |project| [project.name, boot.configuration(project.name, env_name: env_name)] }
        end
      end
    end
  end
end
