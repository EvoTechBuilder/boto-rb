# frozen_string_literal: true

module Boto
  module CLI
    module Frontend
      # A frontend with config/plugins.rb is a Ruby app that serves its dist/ (proposal 0041). Without the file it is
      # the spa of proposal 0040, served as files. The core applies the same rule in Boot.
      module AppFile
        PLUGINS_FILE = File.join("config", "plugins.rb")

        module_function

        def with_app?(project, root:)
          Boto::Templates.frontend?(project.template) && File.file?(File.join(root, project.path, PLUGINS_FILE))
        end
      end
    end
  end
end
